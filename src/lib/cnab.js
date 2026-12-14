// Remessa de pagamentos CNAB 240 (padrão FEBRABAN, layout de arquivo 103 e de lote 046): crédito em conta e TED.
// Cada banco homologa o arquivo antes do primeiro uso e pode exigir ajustes (convênio, campos reservados).
const limpa = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().replace(/[^A-Z0-9 .,\/&()\-]/g, ' ')
const A = (v, n) => limpa(v).slice(0, n).padEnd(n, ' ')                          // alfanumérico: à esquerda, completa com brancos
const N = (v, n) => String(v ?? '').replace(/\D/g, '').slice(-n).padStart(n, '0')   // numérico: à direita, completa com zeros
const V = (v, n) => N(Math.round(Number(v) * 100), n)                             // valor com 2 casas, sem vírgula
const B = (n) => ' '.repeat(n)
const dv = (v) => { const s = limpa(v).trim(); return s ? s.slice(0, 1) : ' ' }
const dma = (iso) => iso.slice(8, 10) + iso.slice(5, 7) + iso.slice(0, 4)
const reg = (partes, rotulo) => { const l = partes.join(''); if (l.length !== 240) throw new Error(`Registro ${rotulo} com ${l.length} posições (deveria ter 240).`); return l }

// r: resultado de fin_remessa_gerar; agora: Date da geração
export function montarCnab240(r, agora = new Date()) {
  const c = r.conta; if (!r.linhas?.length) throw new Error('Não há pagamento para incluir no arquivo.')
  const p2 = (x) => String(x).padStart(2, '0')
  const hoje = `${agora.getFullYear()}-${p2(agora.getMonth() + 1)}-${p2(agora.getDate())}`; const hora = p2(agora.getHours()) + p2(agora.getMinutes()) + p2(agora.getSeconds())
  const empresa = [N(c.banco, 3)]   // prefixo comum montado em cada registro
  const idEmpresa = '2' + N(c.cnpj, 14) + A(c.convenio, 20) + N(c.agencia, 5) + dv(c.agencia_dv) + N(c.conta, 12) + dv(c.conta_dv) + ' ' + A(c.titular, 30)
  const out = [reg([empresa[0], '0000', '0', B(9), idEmpresa, A(c.banco_nome || 'BANCO', 30), B(10), '1', dma(hoje), hora, N(r.sequencial, 6), '103', '01600', B(20), B(20), B(29)], 'header de arquivo')]
  // um lote por tipo de serviço (20 fornecedores, 30 salários) e forma (01 crédito em conta no mesmo banco, 41 TED para outro banco)
  const grupos = {}
  for (const l of r.linhas) { const forma = N(l.banco, 3) === N(c.banco, 3) ? '01' : '41'; (grupos[l.servico + forma] ||= { servico: l.servico, forma, itens: [] }).itens.push(l) }
  let nLote = 0, nReg = 1, total = 0
  for (const k of Object.keys(grupos).sort()) { const g = grupos[k]; nLote++; const lote = N(nLote, 4); let seq = 0, soma = 0
    out.push(reg([empresa[0], lote, '1', 'C', g.servico, g.forma, '046', ' ', idEmpresa, B(40), B(30), N(0, 5), B(15), B(20), N(0, 5), B(3), B(2), '01', B(6), B(10)], 'header de lote'))
    for (const l of g.itens) { const ted = g.forma === '41'; const doc = String(l.doc).replace(/\D/g, '')
      out.push(reg([empresa[0], lote, '3', N(++seq, 5), 'A', '0', '00', ted ? '018' : '000', N(l.banco, 3), N(l.agencia, 5), ' ', N(l.conta, 12), dv(l.conta_dv), ' ', A(l.nome, 30),
        A((l.origem + l.origem_id).replace(/[^A-Za-z0-9]/g, '').slice(-20), 20), dma(r.data), 'BRL', N(0, 15), V(l.valor, 15), B(20), N(0, 8), N(0, 15), A(l.ref, 40), B(2), ted ? (g.servico === '30' ? '00004' : '00005') : B(5), B(2), B(3), '0', B(10)], 'segmento A'))
      out.push(reg([empresa[0], lote, '3', N(++seq, 5), 'B', B(3), doc.length === 14 ? '2' : '1', N(doc, 14), B(30), N(0, 5), B(15), B(15), B(20), N(0, 5), B(3), B(2), dma(r.data), V(l.valor, 15), N(0, 15), N(0, 15), N(0, 15), N(0, 15), B(15), '0', N(0, 6), N(0, 8)], 'segmento B'))
      soma += Math.round(Number(l.valor) * 100) }
    out.push(reg([empresa[0], lote, '5', B(9), N(seq + 2, 6), N(soma, 18), N(0, 18), N(0, 6), B(165), B(10)], 'trailer de lote'))
    nReg += seq + 2; total += soma }
  out.push(reg([empresa[0], '9999', '9', B(9), N(nLote, 6), N(nReg + 1, 6), N(0, 6), B(205)], 'trailer de arquivo'))
  return { texto: out.join('\r\n') + '\r\n', lotes: nLote, registros: nReg + 1, pagamentos: r.linhas.length, total: total / 100,
    nome: `PG${N(c.banco, 3)}_${dma(r.data)}_${N(r.sequencial, 6)}.REM` }
}
