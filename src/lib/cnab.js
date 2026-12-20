// Remessa de pagamentos CNAB 240 (padrão FEBRABAN, layout de arquivo 103 e de lote 046): crédito em conta, TED e PIX.
// Cada banco homologa o arquivo antes do primeiro uso e pode exigir ajustes (convênio, campos reservados).
const limpa = (s) => String(s ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase().replace(/[^A-Z0-9 .,\/&()\-]/g, ' ')
const A = (v, n) => limpa(v).slice(0, n).padEnd(n, ' ')                          // alfanumérico: à esquerda, completa com brancos
const N = (v, n) => String(v ?? '').replace(/\D/g, '').slice(-n).padStart(n, '0')   // numérico: à direita, completa com zeros
const V = (v, n) => N(Math.round(Number(v) * 100), n)                             // valor com 2 casas, sem vírgula
const B = (n) => ' '.repeat(n)
const K = (v, n) => String(v ?? '').replace(/[^\x21-\x7e]/g, '').slice(0, n).padEnd(n, ' ')   // chave PIX: como foi cadastrada (e-mail em minúsculas, +55 no telefone)
const PIX = { telefone: '01', email: '02', cpf_cnpj: '03', aleatoria: '04' }
// telefone da chave PIX com o código do país: DDD + número tem 10 ou 11 dígitos (o DDD 55 existe, no RS); só com 12 ou 13 o 55 inicial já é o do país
export const foneE164 = (v) => { const d = String(v ?? '').replace(/\D/g, '').replace(/^0+/, ''); return '+' + (d.length >= 12 && d.startsWith('55') ? d : '55' + d) }
export const formaDe = (l, bancoEmpresa) => (l.pix_tipo ? '45' : N(l.banco, 3) === N(bancoEmpresa, 3) ? '01' : '41')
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
  // um lote por tipo de serviço (20 fornecedores, 30 salários) e forma (01 crédito em conta no mesmo banco, 41 TED para outro banco, 45 PIX)
  const grupos = {}
  for (const l of r.linhas) { const forma = formaDe(l, c.banco); (grupos[l.servico + forma] ||= { servico: l.servico, forma, itens: [] }).itens.push(l) }
  let nLote = 0, nReg = 1, total = 0
  for (const k of Object.keys(grupos).sort()) { const g = grupos[k]; nLote++; const lote = N(nLote, 4); let seq = 0, soma = 0
    out.push(reg([empresa[0], lote, '1', 'C', g.servico, g.forma, '046', ' ', idEmpresa, B(40), B(30), N(0, 5), B(15), B(20), N(0, 5), B(3), B(2), '01', B(6), B(10)], 'header de lote'))
    for (const l of g.itens) { const ted = g.forma === '41', pix = g.forma === '45'; const doc = String(l.doc).replace(/\D/g, '')
      out.push(reg([empresa[0], lote, '3', N(++seq, 5), 'A', '0', '00', pix ? '009' : ted ? '018' : '000', N(l.banco, 3), N(l.agencia, 5), ' ', N(l.conta, 12), dv(l.conta_dv), ' ', A(l.nome, 30),
        A((l.origem + l.origem_id).replace(/[^A-Za-z0-9]/g, '').slice(-20), 20), dma(r.data), 'BRL', N(0, 15), V(l.valor, 15), B(20), N(0, 8), N(0, 15), A(l.ref, 40), B(2), ted ? (g.servico === '30' ? '00004' : '00005') : B(5), B(2), B(3), '0', B(10)], 'segmento A'))
      if (pix) {   // segmento B do PIX: forma de iniciação e chave (com chave CPF/CNPJ, vale a inscrição do favorecido)
        const fone = l.pix_tipo === 'telefone' ? foneE164(l.pix_chave) : null
        out.push(reg([empresa[0], lote, '3', N(++seq, 5), 'B', PIX[l.pix_tipo] + ' ', doc.length === 14 ? '2' : '1', N(doc, 14), B(35), B(60), K(l.pix_tipo === 'cpf_cnpj' ? '' : fone || (l.pix_tipo === 'email' ? String(l.pix_chave).toLowerCase() : l.pix_chave), 99), N(0, 6), N(0, 8)], 'segmento B (PIX)'))
      } else
      out.push(reg([empresa[0], lote, '3', N(++seq, 5), 'B', B(3), doc.length === 14 ? '2' : '1', N(doc, 14), B(30), N(0, 5), B(15), B(15), B(20), N(0, 5), B(3), B(2), dma(r.data), V(l.valor, 15), N(0, 15), N(0, 15), N(0, 15), N(0, 15), B(15), '0', N(0, 6), N(0, 8)], 'segmento B'))
      soma += Math.round(Number(l.valor) * 100) }
    out.push(reg([empresa[0], lote, '5', B(9), N(seq + 2, 6), N(soma, 18), N(0, 18), N(0, 6), B(165), B(10)], 'trailer de lote'))
    nReg += seq + 2; total += soma }
  out.push(reg([empresa[0], '9999', '9', B(9), N(nLote, 6), N(nReg + 1, 6), N(0, 6), B(205)], 'trailer de arquivo'))
  return { texto: out.join('\r\n') + '\r\n', lotes: nLote, registros: nReg + 1, pagamentos: r.linhas.length, total: total / 100,
    nome: `PG${N(c.banco, 3)}_${dma(r.data)}_${N(r.sequencial, 6)}.REM` }
}

// ---------- retorno do banco (mesmo layout da remessa, com as ocorrências nas posições 231 a 240 de cada registro)
const OCORRENCIAS = { '00': 'Pagamento efetuado', '03': 'Débito autorizado pela agência: efetuado', BD: 'Inclusão efetuada com sucesso (agendado)', BE: 'Alteração efetuada com sucesso', BF: 'Exclusão efetuada com sucesso',
  '01': 'Insuficiência de fundos', '02': 'Crédito ou débito cancelado pelo pagador ou credor', AA: 'Controle inválido', AB: 'Tipo de operação inválido', AC: 'Tipo de serviço inválido', AD: 'Forma de lançamento inválida',
  AE: 'Tipo ou número de inscrição inválido', AF: 'Código de convênio inválido', AG: 'Agência, conta ou dígito inválido', AH: 'Número sequencial do registro no lote inválido', AI: 'Código de segmento de detalhe inválido',
  AJ: 'Tipo de movimento inválido', AK: 'Código da câmara de compensação do banco favorecido inválido', AL: 'Código do banco favorecido inválido', AM: 'Agência do favorecido inválida', AN: 'Conta ou dígito do favorecido inválido',
  AO: 'Nome do favorecido não informado', AP: 'Data de lançamento inválida', AQ: 'Tipo ou quantidade da moeda inválido', AR: 'Valor do lançamento inválido', AT: 'Tipo ou número de inscrição do favorecido inválido',
  BG: 'Agência ou conta impedida legalmente', BH: 'Empresa não pagou salário', BI: 'Falecimento do mutuário', CA: 'Código de barras: banco inválido', HA: 'Lote não aceito', HB: 'Inscrição da empresa inválida para o contrato',
  HC: 'Convênio com a empresa inexistente ou inválido', HD: 'Agência ou conta da empresa inexistente ou inválida', TA: 'Lote não aceito: totais do lote com diferença', ZA: 'Agência ou conta do favorecido substituída' }
const PAGO = ['00', '03'], ACEITO = ['BD', 'BE', 'ZA']
const amd = (d) => (/^\d{8}$/.test(d) && d !== '00000000' ? `${d.slice(4)}-${d.slice(2, 4)}-${d.slice(0, 2)}` : null)

export function lerRetorno240(texto) {
  const L = String(texto).split(/\r?\n/).filter((l) => l.trim())
  if (!L.length || L.some((l) => l.length !== 240)) throw new Error('O arquivo não está no formato CNAB 240 (todas as linhas devem ter 240 posições).')
  const h = L[0]; if (h[7] !== '0') throw new Error('O arquivo não começa com o registro de cabeçalho.')
  if (h[142] === '1') throw new Error('Este é um arquivo de remessa (o que a empresa envia), não o retorno do banco.')
  const pagamentos = []
  for (const l of L) { if (l[7] !== '3' || l[13] !== 'A') continue
    const cod = (l.slice(230, 240).match(/.{2}/g) || []).map((x) => x.trim()).filter(Boolean)
    const pago = cod.some((c) => PAGO.includes(c)); const rejeitado = !pago && cod.some((c) => !ACEITO.includes(c))
    pagamentos.push({ chave: l.slice(73, 93).trim(), nome: l.slice(43, 73).trim(), banco: l.slice(20, 23), data: amd(l.slice(154, 162)) || amd(l.slice(93, 101)), valor: (Number(l.slice(162, 177)) || Number(l.slice(119, 134))) / 100,
      ocorrencias: cod, situacao: pago ? 'pago' : rejeitado ? 'rejeitado' : 'agendado', motivo: cod.map((c) => OCORRENCIAS[c] || 'Ocorrência ' + c).join('; ') || 'Sem ocorrência informada' }) }
  if (!pagamentos.length) throw new Error('O arquivo não traz nenhum pagamento (segmento A).')
  return { banco: h.slice(0, 3), empresa: h.slice(72, 102).trim(), sequencial: Number(h.slice(157, 163)), gerado: amd(h.slice(143, 151)), pagamentos }
}
