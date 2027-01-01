// Gerador mínimo de planilha .xlsx (Excel), sem dependências: um arquivo ZIP sem compressão com o XML da pasta de trabalho.
const enc = new TextEncoder()
const CRC = (() => { const t = new Uint32Array(256); for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0 } return t })()
const crc32 = (b) => { let c = 0xffffffff; for (let i = 0; i < b.length; i++) c = CRC[(c ^ b[i]) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0 }
const esc = (s) => String(s).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')
const col = (n) => { let s = ''; for (n++; n > 0; n = Math.floor((n - 1) / 26)) s = String.fromCharCode(65 + ((n - 1) % 26)) + s; return s }

function zip(arquivos) {
  const partes = []; const central = []; let pos = 0
  const u16 = (v) => [v & 255, (v >> 8) & 255]; const u32 = (v) => [v & 255, (v >>> 8) & 255, (v >>> 16) & 255, (v >>> 24) & 255]
  for (const [nome, texto] of arquivos) {
    const n = enc.encode(nome); const d = enc.encode(texto); const c = crc32(d)
    const cab = [...u32(0x04034b50), ...u16(20), ...u16(0x0800), ...u16(0), ...u16(0), ...u16(0x21), ...u32(c), ...u32(d.length), ...u32(d.length), ...u16(n.length), ...u16(0)]
    partes.push(new Uint8Array(cab), n, d)
    central.push(new Uint8Array([...u32(0x02014b50), ...u16(20), ...u16(20), ...u16(0x0800), ...u16(0), ...u16(0), ...u16(0x21), ...u32(c), ...u32(d.length), ...u32(d.length), ...u16(n.length), ...u16(0), ...u16(0), ...u16(0), ...u16(0), ...u32(0), ...u32(pos)]), n)
    pos += cab.length + n.length + d.length
  }
  const tam = central.reduce((a, b) => a + b.length, 0)
  const fim = new Uint8Array([...u32(0x06054b50), ...u16(0), ...u16(0), ...u16(arquivos.length), ...u16(arquivos.length), ...u32(tam), ...u32(pos), ...u16(0)])
  const tudo = [...partes, ...central, fim]; const out = new Uint8Array(tudo.reduce((a, b) => a + b.length, 0)); let o = 0
  for (const p of tudo) { out.set(p, o); o += p.length }
  return out
}

// abas: [{ nome, cabecalho: [..], linhas: [[..]] }] · número vira célula numérica; o resto, texto
export function montarXlsx(abas) {
  const nomes = []; const usados = new Set()
  for (const a of abas) { let n = String(a.nome || 'Planilha').replace(/[\\/?*[\]:]/g, ' ').trim().slice(0, 31) || 'Planilha'; let k = 2; const base = n; while (usados.has(n.toLowerCase())) n = base.slice(0, 28) + ' ' + k++; usados.add(n.toLowerCase()); nomes.push(n) }
  const folha = (a) => {
    const todas = [a.cabecalho || [], ...a.linhas]
    const larg = []; todas.forEach((l) => l.forEach((v, j) => { larg[j] = Math.min(60, Math.max(larg[j] || 8, String(v ?? '').length + 2)) }))
    const cel = (v, i, j) => {
      const r = col(j) + (i + 1); const cab = i === 0 && a.cabecalho
      if (v == null || v === '') return ''
      if (typeof v === 'number' && Number.isFinite(v) && !cab) return `<c r="${r}" s="${Number.isInteger(v) ? 0 : 2}"><v>${v}</v></c>`
      return `<c r="${r}" t="inlineStr"${cab ? ' s="1"' : ''}><is><t xml:space="preserve">${esc(v)}</t></is></c>`
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      + (a.cabecalho ? '<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>' : '')
      + (larg.length ? '<cols>' + larg.map((w, j) => `<col min="${j + 1}" max="${j + 1}" width="${w}" customWidth="1"/>`).join('') + '</cols>' : '')
      + '<sheetData>' + todas.map((l, i) => `<row r="${i + 1}">${l.map((v, j) => cel(v, i, j)).join('')}</row>`).join('') + '</sheetData></worksheet>'
  }
  return zip([
    ['[Content_Types].xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      + abas.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('') + '</Types>'],
    ['_rels/.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'],
    ['xl/workbook.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      + nomes.map((n, i) => `<sheet name="${esc(n)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('') + '</sheets></workbook>'],
    ['xl/_rels/workbook.xml.rels', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      + abas.map((_, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')
      + `<Relationship Id="rId${abas.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`],
    ['xl/styles.xml', '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      + '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFF2E9D8"/><bgColor indexed="64"/></patternFill></fill></fills>'
      + '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      + '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/><xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'],
    ...abas.map((a, i) => [`xl/worksheets/sheet${i + 1}.xml`, folha(a)]),
  ])
}

// "R$ 1.234,56", "1.234,56", "-12,5", "(3,00)" e "45" viram número; datas, códigos e textos ficam como estão
export function valorCelula(t) {
  const s = String(t ?? '').replace(/ /g, ' ').replace(/\s+/g, ' ').trim()
  if (!s || s === '—') return ''
  const m = s.replace(/^R\$\s?/, '').replace(/^[−–]/, '-').replace(/^([+-]?)R\$\s?/, '$1')
  if (/^[+-]?\d{1,3}(\.\d{3})*(,\d+)?$/.test(m) || /^[+-]?\d+(,\d+)?$/.test(m)) { if (/^[+-]?0\d/.test(m)) return s; return Number(m.replace(/\./g, '').replace(',', '.')) }
  return s
}

function baixar(nome, bytes) {
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([bytes], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' })); a.download = nome.replace(/\.(csv|xlsx)$/i, '') + '.xlsx'
  document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 2000)
}
export const baixarExcel = (nome, cabecalho, linhas, aba) => baixar(nome, montarXlsx([{ nome: aba || 'Dados', cabecalho, linhas }]))

// exporta as tabelas que estão na tela (um bloco ou uma janela), uma aba por tabela, exatamente como o usuário está vendo
function abasDaTela(raiz) {
  return [...raiz.querySelectorAll('table')].map((t, i) => {
    // campo numérico já vem com ponto decimal: vira número direto, sem passar pela leitura de "1.234,56"
    const txt = (c) => { const f = c.querySelector('input:not([type=checkbox]):not([type=file]), select, textarea'); if (f) { if (f.tagName === 'SELECT') return f.selectedOptions[0]?.textContent || ''; if (f.type === 'number') { const v = Number(f.value); return f.value !== '' && Number.isFinite(v) ? v : '' } return f.value } const k = c.querySelector('input[type=checkbox]'); if (k) return k.checked ? 'sim' : ''; return c.innerText }
    // célula que desce por várias linhas (rowSpan) ocupa a mesma coluna nas linhas de baixo, para nada sair deslocado
    let desce = []
    const linha = (tr, cab) => { const o = []; const pula = () => { while (desce[o.length] > 0) { desce[o.length]--; o.push('') } }
      for (const c of tr.children) { pula(); const v = txt(c); const col0 = o.length; o.push(cab ? c.textContent.replace(/\s+/g, ' ').trim() : typeof v === 'number' ? v : valorCelula(v)); for (let k = 1; k < (c.colSpan || 1); k++) o.push('')
        if ((c.rowSpan || 1) > 1) for (let k = col0; k < o.length; k++) desce[k] = c.rowSpan - 1 }
      pula(); return o }
    const cab = t.tHead?.rows[0] ? linha(t.tHead.rows[0], true) : null
    const linhas = [...t.tBodies].flatMap((b) => [...b.rows]).filter((r) => !r.querySelector('td.vazio')).map((r) => linha(r, false))
    const h3 = t.closest('section')?.querySelector('h3'); let titulo = ''
    if (h3) { for (const no of h3.childNodes) { if (no.nodeType !== 3) break; titulo += no.textContent } } else titulo = t.previousElementSibling?.matches?.('h4, p') ? t.previousElementSibling.textContent : ''
    return { nome: (titulo.trim() || 'Tabela ' + (i + 1)), cabecalho: cab, linhas }
  }).filter((a) => a.linhas.length)
}
export function tabelasParaExcel(raiz, nome) {
  const abas = abasDaTela(raiz)
  if (!abas.length) return false
  baixar(nome, montarXlsx(abas)); return true
}
// a mesma planilha, sem baixar: os bytes do arquivo (ou null quando a tela não tem tabela com dados)
export const TIPO_XLSX = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
export function planilhaDaTela(raiz) { const abas = raiz ? abasDaTela(raiz) : []; return abas.length ? montarXlsx(abas) : null }
export const zipTexto = zip
