// Gera docs/definicoes-pendentes-cliente.docx (versão para a DAS responder) a partir do .md, com a identidade da Drap.
// Uso: node definicoes-word.cjs   (ou pelo gerar.cjs, que chama este arquivo)
const fs = require('fs'), path = require('path')
const RAIZ = path.resolve(__dirname, '..', '..')
const { Document, Packer, Paragraph, TextRun, Table, TableRow, TableCell, WidthType, ShadingType, BorderStyle, HeadingLevel, AlignmentType, LevelFormat, Footer, Header, ImageRun, TabStopType, PageNumber, TableLayoutType, VerticalAlign } = require('docx')
const md = fs.readFileSync(path.join(RAIZ, 'docs/definicoes-pendentes-cliente.md'), 'utf8').replace(/\r\n/g, '\n').split('\n')
// identidade da Drap: azul-noite, roxo e vermelho da marca
const F = 'Arial', ESC = '1A1638', AM = 'FD2F44', CINZA = '45286E', BD = 'CFC8EA', ROXO = '7A4BD6', SUAVE = '5B5878'
const LOGO = fs.readFileSync(path.join(__dirname, 'logo-drap.png'))
const logo = (h) => new ImageRun({ type: 'png', data: LOGO, transformation: { width: Math.round(h * 443 / 448), height: h } })
// **negrito** dentro do texto
const runs = (t, o = {}) => t.split(/(\*\*[^*]+\*\*)/).filter(Boolean).map((p) => p.startsWith('**') ? new TextRun({ text: p.slice(2, -2), bold: true, font: F, ...o }) : new TextRun({ text: p, font: F, ...o }))
const P = (t, o = {}) => new Paragraph({ children: runs(t, o.run), spacing: { before: 0, after: 120, line: 288 }, ...o.par })
const borda = { style: BorderStyle.SINGLE, size: 4, color: BD }; const bordas = { top: borda, bottom: borda, left: borda, right: borda }
const cel = (filhos, w, o = {}) => new TableCell({ children: filhos, width: { size: w, type: WidthType.DXA }, borders: bordas, margins: { top: 80, bottom: 80, left: 110, right: 110 }, verticalAlign: VerticalAlign.TOP, ...o })
const cab = (t, w) => cel([new Paragraph({ children: [new TextRun({ text: t, bold: true, font: F, size: 19, color: 'FFFFFF' })] })], w, { shading: { type: ShadingType.CLEAR, fill: CINZA, color: 'auto' } })
const tabela = (larg, cabs, linhas) => new Table({ width: { size: larg.reduce((a, b) => a + b, 0), type: WidthType.DXA }, columnWidths: larg, layout: TableLayoutType.FIXED,
  rows: [new TableRow({ tableHeader: true, children: cabs.map((c, i) => cab(c, larg[i])) }), ...linhas] })
const corpo = []; let perguntas = [], tab = null
const W = [560, 4370, 4096]
const fechaPerguntas = () => { if (!perguntas.length) return
  corpo.push(tabela(W, ['Nº', 'Definição, padrão e opções', 'Escolha da DAS'], perguntas.map(([n, t]) => new TableRow({ cantSplit: true, height: { value: 1250, rule: 'atLeast' }, children: [
    cel([new Paragraph({ children: [new TextRun({ text: n, bold: true, font: F, size: 20 })], alignment: AlignmentType.CENTER })], W[0]),
    cel([new Paragraph({ children: runs(t, { size: 20 }), spacing: { line: 276 } })], W[1]), cel([new Paragraph({ children: [new TextRun({ text: '', font: F, size: 20 })] })], W[2])] }))))
  corpo.push(new Paragraph({ children: [], spacing: { after: 80 } })); perguntas = [] }
const fechaTab = () => { if (!tab) return; const [c, ...ls] = tab; const larg = [2300, 1700, 2700, 2326]
  corpo.push(tabela(larg, [...c, 'Resposta da DAS'], ls.map((l) => new TableRow({ cantSplit: true, height: { value: 900, rule: 'atLeast' }, children: [...l.map((x, i) => cel([new Paragraph({ children: runs(x, { size: 20 }), spacing: { line: 276 } })], larg[i])), cel([new Paragraph({ children: [] })], larg[3])] }))))
  corpo.push(new Paragraph({ children: [], spacing: { after: 80 } })); tab = null }
for (const l of md.slice(1)) { let m
  if ((m = l.match(/^(\d+)\. (.*)$/))) { perguntas.push([m[1], m[2]]); continue }
  if (l.startsWith('|')) { if (/^\|[-| ]+\|$/.test(l)) continue; (tab = tab || []).push(l.split('|').slice(1, -1).map((x) => x.trim())); continue }
  if (!l.trim()) continue
  fechaPerguntas(); fechaTab()
  if (l.startsWith('## ')) corpo.push(new Paragraph({ heading: HeadingLevel.HEADING_1, children: [new TextRun({ text: l.slice(3), font: F })] }))
  else if (l.startsWith('- ')) corpo.push(new Paragraph({ numbering: { reference: 'marcas', level: 0 }, keepNext: true, keepLines: true, children: runs(l.slice(2)), spacing: { after: 60, line: 276 } }), new Paragraph({ children: [new TextRun({ text: 'Resposta da DAS: ', bold: true, font: F })], indent: { left: 360 }, spacing: { after: 200 }, border: { bottom: { style: BorderStyle.SINGLE, size: 4, color: BD, space: 12 } } }))
  else corpo.push(P(l)) }
fechaPerguntas(); fechaTab()
const doc = new Document({ creator: 'Drap Softwarehouse & Business', title: 'Definições pendentes para a DAS Engenharia',
  styles: { default: { document: { run: { font: F, size: 22 } },
    title: { run: { font: F, size: 40, bold: true, color: ESC }, paragraph: { spacing: { before: 0, after: 60 }, keepNext: true } },
    heading1: { run: { font: F, size: 26, bold: true, color: ESC }, paragraph: { spacing: { before: 320, after: 140 }, keepNext: true, border: { bottom: { style: BorderStyle.SINGLE, size: 12, color: AM, space: 4 } } } } } },
  numbering: { config: [{ reference: 'marcas', levels: [{ level: 0, format: LevelFormat.BULLET, text: '•', alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 360, hanging: 260 } } } }] }] },
  sections: [{ properties: { page: { margin: { top: 1300, bottom: 1200, left: 1440, right: 1440 } } },
    headers: { default: new Header({ children: [new Paragraph({ tabStops: [{ type: TabStopType.RIGHT, position: 9026 }], spacing: { after: 0 }, border: { bottom: { style: BorderStyle.SINGLE, size: 4, color: BD, space: 5 } },
      children: [logo(15), new TextRun({ text: '  DRAP', bold: true, font: F, size: 17, color: ESC, characterSpacing: 40 }), new TextRun({ text: '   Softwarehouse & Business', font: F, size: 15, color: SUAVE }), new TextRun({ text: '\tDefinições pendentes · EAR · DAS Engenharia', font: F, size: 15, color: SUAVE })] })] }) },
    footers: { default: new Footer({ children: [new Paragraph({ tabStops: [{ type: TabStopType.RIGHT, position: 9026 }], children: [new TextRun({ text: 'Para resposta da DAS Engenharia · dezembro de 2026', font: F, size: 15, color: SUAVE }), new TextRun({ children: ['\tPágina ', PageNumber.CURRENT], font: F, size: 15, color: SUAVE })] })] }) },
    children: [new Paragraph({ children: [new TextRun({ text: 'PLATAFORMA EAR · DAS ENGENHARIA', font: F, size: 16, bold: true, color: ROXO, characterSpacing: 30 })], spacing: { after: 60 } }),
      new Paragraph({ heading: HeadingLevel.TITLE, children: [new TextRun({ text: 'Definições pendentes para a DAS Engenharia', font: F })] }),
      new Paragraph({ children: [new TextRun({ text: 'Para resposta da DAS Engenharia · dezembro de 2026', font: F, size: 20, color: SUAVE })], spacing: { after: 160 }, border: { bottom: { style: BorderStyle.SINGLE, size: 18, color: AM, space: 6 } } }),
      tabela([6026, 3000], ['Respondido por (nome e função)', 'Data'], [new TableRow({ height: { value: 520, rule: 'atLeast' }, children: [cel([new Paragraph({ children: [] })], 6026), cel([new Paragraph({ children: [] })], 3000)] })]), new Paragraph({ children: [], spacing: { after: 120 } }), ...corpo] }] })
const pronto = Packer.toBuffer(doc).then((b) => { const alvo = path.join(RAIZ, 'docs/definicoes-pendentes-cliente.docx'); fs.writeFileSync(alvo, b); console.log('definicoes (Word)'.padEnd(18), path.relative(RAIZ, alvo)); return alvo })
module.exports = pronto
