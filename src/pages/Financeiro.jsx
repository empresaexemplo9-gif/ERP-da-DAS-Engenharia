import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { montarCnab240, lerRetorno240, formaDe } from '../lib/cnab'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, dataBR, mesBR, hojeISO, fimDoMes, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { DetalheTitulo, BoletoForm, ConciliarVarios, ChipsDocs, SIT_BOLETO, raiz, ehReal, recebeBoleto, docsDe } from './FinTitulo'

const SIT = { aberto: ['Em aberto', ''], programado: ['Programado', 'azul'], pago: ['Pago', 'ok'], pendente_aprovacao: ['Pendente de aprovação', 'alerta'], previsto: ['Previsão (prévia)', 'alerta'], projetado: ['Projetado', ''] }
const ORIGEM = { compra: 'Compra', folha: 'Folha', evento: 'Férias / 13º / rescisão', dgp: 'DGP', guia_folha: 'Guia da folha', avulso: 'Guia / avulso', medicao: 'Medição', terceiro: 'Medição de terceiro', terc_med: 'Medição de terceiro (contrato)', locacao: 'Locação de equipamento', projetado: 'Planejamento / projeção', custo_proj: 'Planejamento / projeção' }
const FORMAS = ['PIX', 'Boleto', 'TED', 'Débito em conta', 'Dinheiro'].map((v) => ({ v, l: v }))
const dias = (a, b) => Math.round((new Date(a + 'T12:00') - new Date(b + 'T12:00')) / 864e5)
const mais = (d, n) => { const x = new Date(d + 'T12:00'); x.setDate(x.getDate() + n); return x.toISOString().slice(0, 10) }
const chave = (t) => t.origem + ':' + t.origem_id

// leitura simples de extrato OFX: data, valor, identificador e histórico de cada lançamento
export const lerOFX = (txt) => [...txt.matchAll(/<STMTTRN>([\s\S]*?)(?=<STMTTRN>|<\/BANKTRANLIST>|$)/gi)].map((m) => {
  const g = (k) => (m[1].match(new RegExp('<' + k + '>([^<\\r\\n]*)', 'i')) || [])[1]?.trim()
  const d = g('DTPOSTED') || ''
  return { data: `${d.slice(0, 4)}-${d.slice(4, 6)}-${d.slice(6, 8)}`, valor: Number((g('TRNAMT') || '').replace(',', '.')), fitid: g('FITID'), memo: g('MEMO') || g('NAME') || '' }
}).filter((x) => /^\d{4}-\d\d-\d\d$/.test(x.data) && x.fitid && Number.isFinite(x.valor) && x.valor !== 0)

export default function Financeiro() {
  const { obra, obras, regra } = useApp()
  const [aba, setAba] = useState('pagar'); const [todas, setTodas] = useState(true); const [filtro, setFiltro] = useState('abertos'); const [sel, setSel] = useState({}); const [emp, setEmp] = useState('')   // empresa do grupo (CNPJ): '' = por obra ou todas
  const [gran, setGran] = useState('semana'); const [mesBanco, setMesBanco] = useState(hojeISO().slice(0, 7)); const [contaExt, setContaExt] = useState(''); const [comProj, setComProj] = useState(true); const [rem, setRem] = useState(null); const [ret, setRet] = useState(null); const [bx, setBx] = useState(null)   // bx: baixa em preenchimento
  const [fx, setFx] = useState(null)   // títulos que formam uma célula do fluxo de caixa
  const [det, setDet] = useState(null); const [bol, setBol] = useState(null); const [cv, setCv] = useState(null)   // detalhe do título, boleto em registro e conciliação com vários títulos
  const { dados, erro, recarregar } = useDados(async () => {
    const pEmp = emp === 'principal' ? null : emp
    const [comps, tit, contasTodas, movs, meds, extrato, caixa, repor, cx, emps, info, boletos, anexos, obs] = await Promise.all([
      todos(() => sb.from('fin_comprovantes').select('origem, origem_id, path').order('origem').order('origem_id')).catch(() => []),
      todos(() => (emp ? sb.rpc('fin_titulos_cnpj', { p_empresa: pEmp }) : sb.rpc('fin_titulos', { p_obra: todas ? null : obra.id })).order('origem').order('origem_id').order('vencimento').order('valor')), q(sb.from('fin_contas').select('*').order('nome')), todos(() => sb.from('fin_movimentos').select('*').order('data', { ascending: false }).order('id')),
      q(sb.from('medicoes').select('id, nf_data, medicao_nf(*)')), Promise.all([0, 1000].map((i) => q(sb.from('fin_extrato').select('*').order('data', { ascending: false }).order('id').range(i, i + 999)))).then((p) => p.flat()),
      todos(() => sb.from('lancamentos_custo').select('*').eq('obra_id', obra.id).eq('origem', 'caixa').eq('cancelado', false).order('data', { ascending: false }).order('id')),
      q(sb.rpc('caixa_a_repor', { p_obra: obra.id })),
      q(sb.rpc('caixa_saldo', { p_obra: obra.id })).then((r) => (Array.isArray(r) ? r[0] : r)).catch(() => null),
      sb.from('empresas_cnpj').select('id, razao, cnpj').eq('ativo', true).order('razao').then((r) => r.data || []),
      // o que acompanha cada título: dados bancários, mês de referência, centro de custo, ordens de compra e documentos; boletos registrados; anexos e observações do financeiro
      todos(() => sb.rpc('fin_titulos_info', { p_obra: null }).order('origem').order('origem_id')).catch(() => []), q(sb.rpc('fin_boletos_lista')).catch(() => []),
      todos(() => sb.from('fin_anexos').select('*').order('em').order('id')).catch(() => []), todos(() => sb.from('fin_obs').select('*').order('origem').order('origem_id')).catch(() => []),
    ])
    // com a empresa escolhida, bancos e conciliação mostram só as contas dela (a principal fica com as contas sem empresa)
    // o saldo de uma conta bancária não depende do filtro: usa todos os títulos pagos nela, de qualquer obra ou empresa
    const titBanco = emp || !todas ? await todos(() => sb.rpc('fin_titulos', { p_obra: null }).order('origem').order('origem_id').order('vencimento').order('valor')) : tit
    const contas = emp ? contasTodas.filter((c) => (emp === 'principal' ? !c.empresa_cnpj_id : c.empresa_cnpj_id === emp)) : contasTodas
    return { tit, titBanco, contas, movs, meds, extrato, caixa, repor: Number(repor) || 0, cx, comps, emps, info, boletos: boletos || [], anexos, obs }
  }, [obra.id, todas, emp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const hoje = hojeISO(); const nomeEmp = emp === 'principal' ? 'empresa principal' : dados.emps.find((x) => x.id === emp)?.razao || 'empresa'
  const cod = (id) => obras.find((o) => o.id === id)?.codigo || '—'
  const optContas = dados.contas.filter((c) => c.ativo).map((c) => ({ v: c.id, l: c.nome }))
  const nomeConta = (id) => dados.contas.find((c) => c.id === id)?.nome || '—'
  const semConta = () => { if (!optContas.length) { avisar('Cadastre ao menos uma conta bancária na aba “Bancos e conciliação”.'); return true } return false }
  const pagar = dados.tit.filter((t) => t.tipo === 'pagar'); const receber = dados.tit.filter((t) => t.tipo === 'receber')
  const emAberto = (t) => ['aberto', 'programado'].includes(t.situacao)
  const ord = (a, b) => (a.vencimento < b.vencimento ? -1 : 1)

  // baixa: o valor pago tem de fechar com o título (saldo + juros + multa − desconto); o formulário refaz a conta a cada campo
  const n2 = (x) => Math.round((Number(x) || 0) * 100) / 100
  const baixar = (t) => { if (semConta()) return
    setBx({ t, data: hoje, conta: t.conta_id || (optContas.length === 1 ? optContas[0].v : ''), valor: String(t.valor), juros: '', multa: '', desconto: '', forma: t.forma || '' }) }
  const bxEsperado = (b) => n2(Number(b.t.valor) + n2(b.juros) + n2(b.multa) - n2(b.desconto))
  const bxMuda = (k, v) => setBx((b) => { const x = { ...b, [k]: v }
    if (['juros', 'multa', 'desconto'].includes(k)) x.valor = String(bxEsperado(x))
    else if (k === 'valor' && b.t.tipo === 'receber') x.desconto = n2(v) > 0 && n2(v) < Number(b.t.valor) ? String(n2(Number(b.t.valor) - n2(v))) : ''   // recebeu menos: a diferença vai para a glosa
    return x })
  const bxSalvar = (e) => { e.preventDefault(); const b = bx; const rec = b.t.tipo === 'receber'
    tentar(async () => { await q(sb.rpc('fin_baixar', { p_origem: b.t.origem, p_id: b.t.origem_id, p_data: b.data, p_conta: b.conta, p_valor: n2(b.valor), p_juros: n2(b.juros), p_multa: n2(b.multa), p_desconto: n2(b.desconto), p_forma: b.forma || null })); setBx(null) },
      recarregar, rec ? 'Recebimento registrado.' : 'Pagamento registrado.') }
  const parcial = async (t) => { if (semConta()) return
    const rec = t.tipo === 'receber'
    const r = await perguntar(rec ? 'Recebimento parcial' : 'Pagamento parcial', [
      { k: 'data', label: rec ? 'Data do crédito' : 'Data do pagamento', type: 'date', req: true, def: hoje }, { k: 'conta', label: 'Conta bancária', req: true, options: optContas, def: t.conta_id || (optContas.length === 1 ? optContas[0].v : '') },
      { k: 'valor', label: rec ? 'Valor recebido agora (R$)' : 'Valor pago agora (R$)', type: 'number', req: true, def: '' }, { k: 'forma', label: 'Forma', options: FORMAS, def: t.forma || '' }],
      { msg: `${t.favorecido || ''} · ${t.documento || t.descricao} · saldo de ${brl(t.valor)}. O título continua em aberto pelo que faltar; a parte ${rec ? 'recebida' : 'paga'} entra no banco na data informada. Para quitar o saldo inteiro, use “${rec ? 'Receber' : 'Pagar'}”.`, ok: 'Registrar parcial' })
    r && tentar(async () => { const s = await q(sb.rpc('fin_parcial', { p_origem: t.origem, p_id: t.origem_id, p_data: r.data, p_conta: r.conta, p_valor: Number(r.valor), p_forma: r.forma || null })); avisar(`Parcial registrada. Saldo em aberto: ${brl(s)}.`, 'ok') }, recarregar) }
  const estornar = async (t) => { const r = await perguntar('Estornar baixa', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { msg: `${t.documento || t.descricao} · ${brl(t.valor_pago)} em ${dataBR(t.pago_em)}. ${String(t.origem_id).includes('#') ? 'O valor volta para o saldo do título' : 'O título volta a ficar em aberto'} e o estorno fica na auditoria.`, ok: 'Estornar', perigo: true })
    r && tentar(() => q(sb.rpc('fin_estornar', { p_origem: t.origem, p_id: t.origem_id, p_motivo: r.motivo })), recarregar) }
  const programar = async () => { if (semConta()) return
    const itens = pagar.filter((t) => sel[chave(t)] && emAberto(t))
    const r = await perguntar(`Programar ${itens.length} pagamento(s)`, [{ k: 'data', label: 'Data do pagamento', type: 'date', req: true, def: hoje }, { k: 'conta', label: 'Conta bancária', req: true, options: optContas, def: optContas.length === 1 ? optContas[0].v : '' }, { k: 'forma', label: 'Forma', options: FORMAS, def: 'PIX' }],
      { msg: `Total de ${brl(soma(itens, (t) => t.valor))}.`, ok: 'Programar' })
    r && tentar(() => q(sb.rpc('fin_programar', { p_itens: itens.map((t) => ({ origem: t.origem, origem_id: t.origem_id })), p_data: r.data, p_conta: r.conta, p_forma: r.forma || null })), () => { setSel({}); recarregar() }, 'Pagamentos programados.') }
  // arquivo de pagamento ao banco: o que está programado para a data, na conta escolhida
  const remessa = async () => { if (semConta()) return
    const prox = pagar.filter((t) => t.situacao === 'programado').map((t) => t.programado_para).sort()[0]
    const r = await perguntar('Arquivo de pagamento ao banco', [{ k: 'data', label: 'Pagamentos programados para', type: 'date', req: true, def: prox || hoje }, { k: 'conta', label: 'Conta que paga', req: true, options: optContas, def: optContas.length === 1 ? optContas[0].v : '' }],
      { msg: 'Gera a remessa CNAB 240 (padrão FEBRABAN) com os pagamentos programados para a data, por PIX (favorecido com chave cadastrada), crédito em conta ou TED: fornecedores, férias, 13º, rescisão e DGP. Guias, boletos e o que foi programado como boleto, dinheiro ou débito em conta não entram. O que já foi em um arquivo anterior, sem rejeição do banco, também fica fora (a tela seguinte permite reenviar). Os títulos continuam programados: dê a baixa depois que o banco confirmar.', ok: 'Gerar arquivo' })
    if (r) gerarRemessa(r.conta, r.data, false) }
  const gerarRemessa = (conta, data, reenviar) => tentar(async () => {
    const d = await q(sb.rpc('fin_remessa_gerar', { p_conta: conta, p_data: data, p_reenviar: reenviar }))
    let arq = null
    if (d.linhas.length) { arq = montarCnab240(d); const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([arq.texto], { type: 'text/plain;charset=us-ascii' })); a.download = arq.nome
      document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 2000) }
    setRem({ ...d, arq, contaId: conta })
  })
  // retorno do banco: lê o arquivo, mostra o que o banco informou e só então aplica as baixas
  const abrirRetorno = async (e) => { const f = e.target.files[0]; e.target.value = ''
    if (!f || semConta()) return
    try { const r = lerRetorno240(new TextDecoder('windows-1252').decode(await f.arrayBuffer()))
      const cand = dados.contas.filter((c) => c.ativo && c.banco_codigo === r.banco)
      setRet({ ...r, nome: f.name, conta: cand.length === 1 ? cand[0].id : optContas.length === 1 ? optContas[0].v : '', res: null })
    } catch (x) { avisar(x.message, 'erro') } }
  const aplicarRetorno = () => tentar(async () => {
    const res = await q(sb.rpc('fin_retorno_aplicar', { p_conta: ret.conta, p_arquivo: ret.nome, p_itens: ret.pagamentos.map((p) => ({ chave: p.chave, nome: p.nome, situacao: p.situacao, data: p.data, valor: p.valor, motivo: p.motivo })) }))
    setRet({ ...ret, res }); const n = res.filter((x) => x.resultado === 'baixado').length
    avisar(n ? `${n} pagamento(s) baixado(s) pelo retorno do banco.` : 'Nenhuma baixa foi feita por este arquivo.', n ? 'ok' : 'alerta')
  }, recarregar)
  const novoAvulso = async () => { const r = await perguntar('Guia de imposto', [{ k: 'descricao', label: 'Descrição', req: true }, { k: 'favorecido', label: 'Favorecido' }, { k: 'documento', label: 'Documento' },
      { k: 'vencimento', label: 'Vencimento', type: 'date', req: true }, { k: 'valor', label: 'Valor (R$)', type: 'number', req: true }, { k: 'obra', label: 'Obra', options: obras.map((o) => ({ v: o.id, l: o.codigo })), def: todas ? '' : obra.id }],
      { msg: 'Use para guias (DARF, GPS, FGTS, ISS). O financeiro não lança despesa própria: custo de obra nasce da compra, da folha ou do lançamento aprovado nas outras telas. Este título não gera custo de obra.', ok: 'Lançar' })
    r && tentar(() => q(sb.from('fin_avulsos').insert({ descricao: r.descricao, favorecido: r.favorecido || null, documento: r.documento || null, vencimento: r.vencimento, valor: Number(r.valor), obra_id: r.obra || null, categoria: 'guia' })), recarregar) }
  const cancelarAvulso = async (t) => { const r = await perguntar('Cancelar título', [{ k: 'motivo', label: 'Motivo do cancelamento', type: 'textarea', req: true }], { msg: 'O título fica registrado como cancelado, com o motivo, quem cancelou e quando.', ok: 'Cancelar título', perigo: true })
    r && tentar(() => q(sb.from('fin_avulsos').update({ cancelado: true, cancelado_motivo: r.motivo }).eq('id', t.origem_id)), recarregar) }
  const retencoes = async (t) => { const n = dados.meds.find((m) => m.id === t.origem_id)?.medicao_nf; const a = Array.isArray(n) ? n[0] : n
    const sug = a ? null : await q(sb.rpc('imp_retencoes_sugeridas', { p_medicao: t.origem_id })).catch(() => null)
    const ini = (k) => String(a?.[k] ?? sug?.[k.replace('_ret', '')] ?? 0)
    const r = await perguntar('Retenções e vencimento da NF', [['iss_ret', 'ISS retido'], ['inss_ret', 'INSS retido'], ['ir_ret', 'IR retido'], ['pcc_ret', 'PIS/COFINS/CSLL retidos'], ['glosa', 'Glosas'], ['material_aplicado', 'Material aplicado destacado na NF']].map(([k, l]) => ({ k, label: l + ' (R$)', type: 'number', def: k === 'glosa' || k === 'material_aplicado' ? String(a?.[k] ?? 0) : ini(k) }))
      .concat([{ k: 'vencimento', label: 'Vencimento (em branco = data da NF + prazo da obra)', type: 'date', def: a?.vencimento || '' }]), { msg: 'O título a receber fica pelo valor líquido das retenções e glosas, que não podem passar do valor da NF. O material aplicado não muda o título: quando informado, a base do ISS na apuração de impostos passa a ser o valor da NF menos o material.' + (sug && Object.values(sug).some(Number) ? ' Os valores abaixo são a sugestão pelas alíquotas cadastradas em Impostos; confira com a NF.' : ''), ok: 'Salvar' })
    r && tentar(() => q(sb.from('medicao_nf').upsert({ medicao_id: t.origem_id, iss_ret: Number(r.iss_ret) || 0, inss_ret: Number(r.inss_ret) || 0, ir_ret: Number(r.ir_ret) || 0, pcc_ret: Number(r.pcc_ret) || 0, glosa: Number(r.glosa) || 0, material_aplicado: Number(r.material_aplicado) || 0, vencimento: r.vencimento || null })), recarregar) }

  const compDe = (t) => dados.comps.find((c) => c.origem === t.origem && c.origem_id === t.origem_id)?.path
  const anexarComp = (t, arq) => arq && tentar(async () => { const p = `${t.obra_id || '00000000-0000-0000-0000-000000000000'}/financeiro/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
    const { error } = await sb.storage.from('anexos').upload(p, arq); if (error) throw new Error(error.message)
    await q(sb.rpc('fin_comprovante', { p_origem: t.origem, p_id: t.origem_id, p_path: p })) }, recarregar, 'Comprovante anexado.')
  // fatura do locador: anexada na medição de locação aprovada do equipamento no mês do título
  const abrirFatura = (t) => tentar(async () => { const [ob, data, ...cod] = t.origem_id.split('#')[0].split(':')
    const ms = await q(sb.from('equip_medicoes').select('anexo_path, equipamentos!inner(codigo)').eq('obra_id', ob).eq('competencia', data.slice(0, 7) + '-01').eq('status', 'aprovada').eq('equipamentos.codigo', cod.join(':')))
    const p = ms[0]?.anexo_path; if (!p) throw new Error('A medição de locação deste equipamento não tem fatura anexada. Peça ao ADM de equipamentos para anexar em “Equipamentos e diesel › Medição de locação”.')
    const { data: u, error } = await sb.storage.from('equip').createSignedUrl(p, 300); if (error) throw new Error(error.message); window.open(u.signedUrl, '_blank', 'noopener') })
  // ---------- o que acompanha o título: informações da origem, boleto, anexos e observação (a baixa parcial usa os do título de origem)
  const infoDe = new Map(dados.info.map((i) => [i.origem + ':' + i.origem_id, i])); const obsDe = new Map(dados.obs.map((o) => [o.origem + ':' + o.origem_id, o]))
  const boletoDe = new Map(dados.boletos.flatMap((b) => (b.titulos || []).map((x) => [x.origem + ':' + x.origem_id, b])))
  const anexosDe = new Map(); dados.anexos.forEach((a) => { const k = a.origem + ':' + a.origem_id; anexosDe.set(k, [...(anexosDe.get(k) || []), a]) })
  const ctx = (t) => { const k = raiz(t); return { info: infoDe.get(k), boleto: t.tipo === 'pagar' ? boletoDe.get(k) : null, anexos: anexosDe.get(k) || [], obs: obsDe.get(k), comp: compDe(t) } }
  const rotOrigem = (t) => (infoDe.get(raiz(t))?.grupo?.startsWith('fech:') ? 'Requisições do fornecedor' : ORIGEM[t.origem])
  const ordensDe = (t) => (infoDe.get(raiz(t))?.ordens || []).map((o) => o.numero).join(', ')
  const original = (k) => soma(dados.titBanco.filter((t) => raiz(t) === k), (t) => t.valor)   // saldo em aberto mais as baixas parciais
  const titulosDe = (b) => (b.titulos || []).map((x) => { const k = x.origem + ':' + x.origem_id; const p = dados.titBanco.find((t) => chave(t) === k); return p && { ...p, original: original(k) } }).filter(Boolean)
  const divergente = (t) => ['maior', 'menor'].includes(boletoDe.get(raiz(t))?.situacao)
  // boleto: os candidatos são os títulos do mesmo favorecido ainda sem boleto; o fechamento do fornecedor já vem com todos os seus títulos marcados
  const abrirBoleto = (b, base) => { const marc = b ? (b.titulos || []).map((x) => x.origem + ':' + x.origem_id) : base.map(raiz); const fav = (b ? titulosDe(b)[0] : base[0])?.favorecido
    const cand = dados.titBanco.filter((t) => recebeBoleto(t) && t.favorecido === fav && (!boletoDe.get(raiz(t)) || boletoDe.get(raiz(t)).id === b?.id) && (t.situacao !== 'pago' || marc.includes(raiz(t)) || t.pago_em >= mais(hoje, -45)))
      .map((t) => ({ ...t, original: original(raiz(t)) })).sort(ord)
    setBol({ boleto: b, marcados: marc, candidatos: cand }) }
  const grupoDe = (t) => { const p = dados.titBanco.find((o) => chave(o) === raiz(t)) || t; const g = infoDe.get(raiz(p))?.grupo
    return g?.startsWith('fech:') ? dados.titBanco.filter((o) => recebeBoleto(o) && infoDe.get(raiz(o))?.grupo === g && !boletoDe.get(raiz(o))) : [p] }
  const boletoSelecionados = () => { const itens = pagar.filter((t) => sel[chave(t)] && emAberto(t))
    if (new Set(itens.map((t) => t.favorecido)).size > 1) return avisar('Um boleto paga títulos de um só favorecido. Marque títulos do mesmo fornecedor.')
    const ja = itens.find((t) => boletoDe.get(raiz(t))); if (ja) return avisar(`“${ja.documento || ja.descricao}” já tem boleto registrado. Abra “Detalhes” para corrigir.`)
    abrirBoleto(null, itens) }
  const programarBoleto = async (b, itens) => { if (semConta()) return
    const r = await perguntar(`Programar ${itens.length} título(s) do boleto`, [{ k: 'data', label: 'Data do pagamento', type: 'date', req: true, def: b.vencimento < hoje ? hoje : b.vencimento }, { k: 'conta', label: 'Conta bancária', req: true, options: optContas, def: optContas.length === 1 ? optContas[0].v : '' }, { k: 'forma', label: 'Forma', options: FORMAS, def: 'Boleto' }],
      { msg: `Boleto de ${brl(b.valor)} com vencimento em ${dataBR(b.vencimento)}. Os títulos em aberto somam ${brl(soma(itens, (t) => t.valor))}.`, ok: 'Programar' })
    r && tentar(() => q(sb.rpc('fin_programar', { p_itens: itens.map((t) => ({ origem: t.origem, origem_id: t.origem_id })), p_data: r.data, p_conta: r.conta, p_forma: r.forma || null })), recarregar, 'Pagamentos programados.') }
  const tDet = det && (dados.tit.find((t) => chave(t) === det) || dados.titBanco.find((t) => chave(t) === det))
  // ---------- saldos por conta
  const saldo = (c) => Number(c.saldo_inicial) + soma(dados.titBanco.filter((t) => t.situacao === 'pago' && t.conta_id === c.id && t.pago_em >= c.data_saldo), (t) => (t.tipo === 'receber' ? 1 : -1) * t.valor_pago)
    + soma(dados.movs.filter((m) => m.conta_id === c.id && m.data >= c.data_saldo), (m) => m.valor)
  const saldoTotal = soma(dados.contas.filter((c) => c.ativo), saldo)
  // ---------- realizado e projetado por banco no mês escolhido
  const porBanco = dados.contas.filter((c) => c.ativo).map((c) => { const ini = mesBanco + '-01', fim = fimDoMes(mesBanco + '-01')
    const pg = dados.titBanco.filter((t) => t.situacao === 'pago' && t.conta_id === c.id && t.pago_em >= c.data_saldo); const mv = dados.movs.filter((m) => m.conta_id === c.id && m.data >= c.data_saldo)
    const sinal = (t) => (t.tipo === 'receber' ? 1 : -1) * t.valor_pago
    const abre = Number(c.saldo_inicial) + soma(pg.filter((t) => t.pago_em < ini), sinal) + soma(mv.filter((m) => m.data < ini), (m) => m.valor)
    const noMes = pg.filter((t) => t.pago_em >= ini && t.pago_em <= fim); const mvMes = soma(mv.filter((m) => m.data >= ini && m.data <= fim), (m) => m.valor)
    const ent = soma(noMes.filter((t) => t.tipo === 'receber'), (t) => t.valor_pago), sai = soma(noMes.filter((t) => t.tipo === 'pagar'), (t) => t.valor_pago)
    const prog = dados.titBanco.filter((t) => t.situacao === 'programado' && t.conta_id === c.id && t.programado_para <= fim)
    const progSai = soma(prog.filter((t) => t.tipo === 'pagar'), (t) => t.valor), progEnt = soma(prog.filter((t) => t.tipo === 'receber'), (t) => t.valor)
    const fecha = abre + ent - sai + mvMes
    return { c, abre, ent, sai, mvMes, fecha, progSai, progEnt, proj: fecha - progSai + progEnt } })

  const Linhas = ({ lista, rec }) => (<div className="rolagem"><table className="fin-titulos">
    <thead><tr>{!rec && <th />}<th>Vencimento</th><th>Obra</th><th>{rec ? 'Cliente' : 'Favorecido'}</th><th>Descrição e documentos</th><th>Origem · mês ref. · CC</th><th className="dir">Valor</th><th>Situação</th><th /></tr></thead>
    <tbody>{lista.map((t) => { const atraso = emAberto(t) && t.vencimento < hoje; const real = ehReal(t); const X = real ? ctx(t) : {}; const docs = real ? docsDe(t, X) : []; const obsTxt = [X.info?.obs, X.obs?.obs].filter(Boolean).join(' · ')
      return <tr key={chave(t)}>{!rec && <td>{emAberto(t) && <input data-grava type="checkbox" checked={!!sel[chave(t)]} onChange={(e) => setSel({ ...sel, [chave(t)]: e.target.checked })} aria-label={'Selecionar ' + (t.documento || t.descricao)} />}</td>}
        <td style={{ whiteSpace: 'nowrap' }}>{dataBR(t.vencimento)}{atraso && <><br /><Selo tom="ruim">{dias(hoje, t.vencimento)} dia(s) de atraso</Selo></>}</td><td>{cod(t.obra_id)}</td><td className="fav">{t.favorecido || '—'}{!rec && X.info?.banco && <><br /><small className="nota">{X.info.banco}</small></>}</td>
        <td className="desc"><span className="corta2" title={t.descricao}>{t.descricao}</span><small className="nota">{t.documento}</small>{obsTxt && <small className="nota corta2" title={obsTxt}>Obs.: {obsTxt}</small>}{docs.length > 0 && <span className="docs"><ChipsDocs docs={docs} aoVerTodos={() => setDet(chave(t))} /></span>}</td>
        <td>{rotOrigem(t)}{X.info?.referencia && <><br /><small className="nota">{mesBR(X.info.referencia)}{X.info.cc || X.info.servico ? ' · ' + (X.info.cc || X.info.servico) : ''}</small></>}</td>
        <td className="dir">{brl(t.valor)}{t.situacao === 'pago' && Number(t.valor_pago) !== Number(t.valor) && <><br /><small className="nota">{rec ? 'recebido' : 'pago'} {brl(t.valor_pago)}</small></>}</td>
        <td><Selo tom={SIT[t.situacao][1]}>{rec && t.situacao === 'pago' ? 'Recebido' : SIT[t.situacao][0]}</Selo>
          {t.situacao === 'programado' && <><br /><small className="nota">{dataBR(t.programado_para)} · {nomeConta(t.conta_id)}{t.forma ? ' · ' + t.forma : ''}</small></>}
          {t.situacao === 'pago' && <><br /><small className="nota">{dataBR(t.pago_em)}{t.conta_id ? ' · ' + nomeConta(t.conta_id) : ''}</small></>}
          {X.boleto && <><br /><button className="link" style={{ padding: 0 }} onClick={() => setDet(chave(t))} title={`Boleto de ${brl(X.boleto.valor)} × ordens de ${brl(X.boleto.soma)}`}><Selo tom={SIT_BOLETO[X.boleto.situacao][1]}>{{ confere: 'Boleto confere', aceito: 'Boleto aceito', maior: 'Boleto diverge', menor: 'Boleto diverge' }[X.boleto.situacao] || 'Boleto'}</Selo></button></>}</td>
        <td className="acoes">{emAberto(t) && <button data-grava className="link" onClick={() => baixar(t)}>{rec ? 'Receber' : 'Pagar'}</button>}
          {real && <button className="link" onClick={() => setDet(chave(t))}>Detalhes</button>}
          {t.situacao === 'pago' && !t.origem_id.includes('#') && t.obra_id && (compDe(t) ? null
            : <label data-grava className="link" style={{ cursor: 'pointer' }}>Anexar comprovante<input type="file" accept=".pdf,image/*" hidden onChange={(e) => { anexarComp(t, e.target.files[0]); e.target.value = '' }} aria-label={'Comprovante de ' + (t.documento || t.descricao)} /></label>)}
          {t.origem === 'locacao' && !(X.info?.docs || []).length && <button className="link" onClick={() => abrirFatura(t)}>Fatura do locador</button>}
          {emAberto(t) && <button data-grava className="link" onClick={() => parcial(t)}>Parcial</button>}
          {rec && t.origem === 'medicao' && t.situacao === 'aberto' && <button data-grava className="link" onClick={() => retencoes(t)}>Retenções</button>}
          {t.situacao === 'pago' && <button data-grava className="link perigo" onClick={() => estornar(t)}>Estornar</button>}
          {t.origem === 'avulso' && emAberto(t) && <button data-grava className="link perigo" onClick={() => cancelarAvulso(t)}>Cancelar</button>}</td></tr> })}
      {!lista.length && <tr><td colSpan="9" className="vazio">Nenhum título.</td></tr>}</tbody></table></div>)
  const filtrar = (l) => l.filter((t) => (filtro === 'abertos' ? emAberto(t) : filtro === 'todos' ? true : filtro === 'boleto_div' ? divergente(t) : t.situacao === filtro)).sort(ord)

  // ---------- fluxo de caixa
  const passo = { dia: 1, semana: 7, mes: 30 }[gran]; const nFut = { dia: 21, semana: 12, mes: 12 }[gran]
  const ini0 = gran === 'mes' ? hoje.slice(0, 8) + '01' : gran === 'semana' ? mais(hoje, -((new Date(hoje + 'T12:00').getDay() + 6) % 7)) : hoje
  const proximo = (d) => { if (gran !== 'mes') return mais(d, passo); const x = new Date(d + 'T12:00'); x.setMonth(x.getMonth() + 1); return x.toISOString().slice(0, 10) }
  const baldes = []; { let d = ini0; for (let i = 0; i < nFut; i++) { const f = proximo(d); baldes.push({ ini: d, fim: mais(f, -1) }); d = f } }
  const dataPrev = (t) => { const d = t.programado_para || t.vencimento; return d < hoje ? hoje : d }   // vencidos em aberto caem no período atual
  const noBalde = (b, d) => d >= b.ini && d <= b.fim
  let acum = saldoTotal, acumPend = saldoTotal
  const fluxo = baldes.map((b) => { const ent = soma(receber.filter((t) => t.situacao === 'aberto' && noBalde(b, dataPrev(t))), (t) => t.valor), prev = soma(receber.filter((t) => t.situacao === 'previsto' && noBalde(b, dataPrev(t))), (t) => t.valor), proj = soma(receber.filter((t) => t.situacao === 'projetado' && noBalde(b, dataPrev(t))), (t) => t.valor)
    const sai = soma(pagar.filter((t) => emAberto(t) && noBalde(b, dataPrev(t))), (t) => t.valor), pend = soma(pagar.filter((t) => t.situacao === 'pendente_aprovacao' && noBalde(b, dataPrev(t))), (t) => t.valor), cproj = soma(pagar.filter((t) => t.situacao === 'projetado' && noBalde(b, dataPrev(t))), (t) => t.valor)
    const p = comProj ? proj - cproj : 0; acum += ent + prev + p - sai; acumPend += ent + prev + p - sai - pend
    return { ...b, ent, prev, proj, cproj, sai, pend, acum, acumPend } })
  // os títulos que formam cada célula do fluxo (mesmos filtros da soma)
  const FX = { ent: ['A receber (NF emitidas)', (b) => receber.filter((t) => t.situacao === 'aberto' && noBalde(b, dataPrev(t)))], prev: ['Previsto (prévias)', (b) => receber.filter((t) => t.situacao === 'previsto' && noBalde(b, dataPrev(t)))],
    proj: ['Faturamento projetado', (b) => receber.filter((t) => t.situacao === 'projetado' && noBalde(b, dataPrev(t)))], sai: ['A pagar (aprovado)', (b) => pagar.filter((t) => emAberto(t) && noBalde(b, dataPrev(t)))],
    cproj: ['Custo projetado', (b) => pagar.filter((t) => t.situacao === 'projetado' && noBalde(b, dataPrev(t)))], pend: ['Compras pendentes de aprovação', (b) => pagar.filter((t) => t.situacao === 'pendente_aprovacao' && noBalde(b, dataPrev(t)))] }
  const cel = (f, k) => (f[k] ? <button className="link" style={{ padding: 0, color: 'inherit' }} title="Abrir os títulos deste valor" aria-label={`${FX[k][0]} em ${rot(f)}: ${brl(f[k])}`} onClick={() => setFx({ tit: `${FX[k][0]} · ${rot(f)}`, itens: FX[k][1](f) })}>{brl(f[k])}</button> : '')
  const rot = (b) => (gran === 'dia' ? dataBR(b.ini).slice(0, 5) : gran === 'semana' ? dataBR(b.ini).slice(0, 5) + ' a ' + dataBR(b.fim).slice(0, 5) : b.ini.slice(5, 7) + '/' + b.ini.slice(0, 4))
  const mesAtual = hoje.slice(0, 7); const pagosMes = soma(pagar.filter((t) => t.situacao === 'pago' && t.pago_em?.startsWith(mesAtual)), (t) => t.valor_pago); const recMes = soma(receber.filter((t) => t.situacao === 'pago' && t.pago_em?.startsWith(mesAtual)), (t) => t.valor_pago)

  // ---------- conciliação
  const linhasExt = dados.extrato.filter((e) => e.conta_id === contaExt)
  const usados = new Set(dados.extrato.filter((e) => e.conciliado).flatMap((e) => (e.ref_tipo === 'titulos' ? (e.refs || []).map((r) => 'titulo|' + r) : [e.ref_tipo + '|' + e.ref_id])))
  // baixas da conta ainda sem conciliação, no mesmo sentido do lançamento do extrato
  const baixasLivres = (e, d = 10) => dados.titBanco.filter((t) => t.situacao === 'pago' && t.conta_id === e.conta_id && (t.tipo === 'receber') === (e.valor > 0) && Math.abs(dias(t.pago_em, e.data)) <= d && !usados.has('titulo|' + chave(t)))
  // um débito que paga vários títulos: os do mesmo boleto ou do mesmo favorecido baixados no mesmo dia, quando a soma fecha com o extrato
  const grupoSug = (e) => { const gs = {}; baixasLivres(e, 3).forEach((t) => { const b = boletoDe.get(raiz(t)); [b && 'b:' + b.id, 'f:' + (t.favorecido || '') + '|' + t.pago_em].filter(Boolean).forEach((g) => { (gs[g] = gs[g] || []).push(t) }) })
    const g = Object.entries(gs).find(([, ts]) => ts.length > 1 && Math.abs(soma(ts, (t) => t.valor_pago) - Math.abs(e.valor)) < 0.005); if (!g) return null
    const b = g[0].startsWith('b:') ? boletoDe.get(raiz(g[1][0])) : null
    return { tipo: 'titulos', ids: g[1].map(chave), txt: `${g[1].length} ${e.valor > 0 ? 'recebimentos' : 'pagamentos'}: ${g[1][0].favorecido || ''}${b ? ' · boleto ' + (b.numero || brl(b.valor)) : ''} (${[...new Set(g[1].map((t) => t.documento || t.descricao))].slice(0, 3).join('; ')})` } }
  const refTxt = (e) => { if (e.ref_tipo === 'movimento') { const m = dados.movs.find((m) => m.id === e.ref_id); return m ? 'Movimento: ' + m.descricao : '' }
    const ts = (e.ref_tipo === 'titulos' ? e.refs || [] : [e.ref_id]).map((k) => dados.titBanco.find((t) => chave(t) === k)).filter(Boolean)
    return ts.length ? (ts.length > 1 ? `${ts.length} títulos (${brl(soma(ts, (t) => t.valor_pago))}): ` : '') + [...new Set(ts.map((t) => `${t.favorecido || ''} · ${t.documento || t.descricao}`))].slice(0, 3).join('; ') : '' }
  const sugestao = (e) => { const t = dados.titBanco.find((t) => t.situacao === 'pago' && t.conta_id === e.conta_id && Math.abs((t.tipo === 'receber' ? 1 : -1) * t.valor_pago - e.valor) < 0.005 && Math.abs(dias(t.pago_em, e.data)) <= 3 && !usados.has('titulo|' + chave(t)))
    if (t) return { tipo: 'titulo', id: chave(t), txt: `${t.tipo === 'receber' ? 'Recebimento' : 'Pagamento'}: ${t.favorecido || ''} · ${t.documento || t.descricao} (${dataBR(t.pago_em)})` }
    const m = dados.movs.find((m) => m.conta_id === e.conta_id && Math.abs(m.valor - e.valor) < 0.005 && Math.abs(dias(m.data, e.data)) <= 3 && !usados.has('movimento|' + m.id))
    return m ? { tipo: 'movimento', id: m.id, txt: `Movimento: ${m.descricao} (${dataBR(m.data)})` } : grupoSug(e) }
  const importar = (arq) => arq && tentar(async () => { const linhas = lerOFX(await arq.text()); if (!linhas.length) throw new Error('Não encontrei lançamentos neste arquivo. Confira se é um extrato OFX.')
    await q(sb.from('fin_extrato').upsert(linhas.map((l) => ({ ...l, conta_id: contaExt })), { onConflict: 'conta_id,fitid', ignoreDuplicates: true })); avisar(`${linhas.length} lançamento(s) lidos; os já importados foram ignorados.`, 'ok') }, recarregar)
  const conciliar = (e, s) => tentar(() => (s.tipo === 'movimento' ? q(sb.from('fin_extrato').update({ conciliado: true, ref_tipo: s.tipo, ref_id: s.id }).eq('id', e.id)) : q(sb.rpc('fin_conciliar', { p_extrato: e.id, p_refs: s.tipo === 'titulos' ? s.ids : [s.id] }))), recarregar)
  const desfazer = (e) => tentar(() => q(sb.from('fin_extrato').update({ conciliado: false, ref_tipo: null, ref_id: null, refs: null }).eq('id', e.id)), recarregar)
  const virarMovimento = async (e) => { const r = await perguntar('Lançar como movimento da conta', [{ k: 'tipo', label: 'Tipo', req: true, def: 'tarifa', options: [['tarifa', 'Tarifa bancária'], ['transferencia', 'Transferência entre contas'], ['aporte', 'Aporte / retirada'], ['rendimento', 'Rendimento'], ['outro', 'Outro']].map(([v, l]) => ({ v, l })) }, { k: 'descricao', label: 'Descrição', req: true, def: e.memo }],
      { msg: `${dataBR(e.data)} · ${brl(e.valor)}. Use para o que não é pagamento nem recebimento de obra.`, ok: 'Lançar e conciliar' })
    r && tentar(async () => { const m = await q(sb.from('fin_movimentos').insert({ conta_id: e.conta_id, data: e.data, valor: e.valor, tipo: r.tipo, descricao: r.descricao }).select().single()); await q(sb.from('fin_extrato').update({ conciliado: true, ref_tipo: 'movimento', ref_id: m.id }).eq('id', e.id)) }, recarregar) }
  const gerarReposicao = async () => (await confirmar(`Será criado um título a pagar de ${brl(dados.repor)} para repor o caixa de ${obra.codigo}.`, { titulo: 'Gerar reposição do caixa', ok: 'Gerar reposição' })) &&
    tentar(() => q(sb.from('fin_avulsos').insert({ obra_id: obra.id, categoria: 'reposicao_caixa', descricao: 'Reposição do caixa da obra ' + obra.codigo, favorecido: 'Caixa da obra', vencimento: hoje, valor: dados.repor })), recarregar, 'Reposição lançada em contas a pagar.')
  const recebidos = receber.filter((t) => t.situacao === 'pago' && t.origem === 'medicao').map((t) => ({ t, nf: dados.meds.find((m) => m.id === t.origem_id)?.nf_data })).filter((x) => x.nf)
  const prazoMedio = recebidos.length ? soma(recebidos, (x) => dias(x.t.pago_em, x.nf)) / recebidos.length : null
  const prazoDe = (l) => ({ n: l.length, media: soma(l, (x) => dias(x.t.pago_em, x.nf)) / l.length, maior: Math.max(...l.map((x) => dias(x.t.pago_em, x.nf))), valor: soma(l, (x) => x.t.valor_pago) })
  const prazos = [...new Set(recebidos.map((x) => x.t.favorecido || '—'))].sort().map((cli) => { const l = recebidos.filter((x) => (x.t.favorecido || '—') === cli)
    return { cli, ...prazoDe(l), obras: [...new Set(l.map((x) => x.t.obra_id))].map((o) => ({ o, ...prazoDe(l.filter((x) => x.t.obra_id === o)) })).sort((a, b) => cod(a.o).localeCompare(cod(b.o))) } })
  const selecionados = pagar.filter((t) => sel[chave(t)] && emAberto(t))
  const SelFiltro = ({ opcoes }) => <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Situação">{opcoes.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>

  return (
    <>
      <div className="linha"><div className="abas">{[['pagar', 'Contas a pagar'], ['receber', 'Contas a receber'], ['fluxo', 'Fluxo de caixa'], ['bancos', 'Bancos e conciliação'], ['caixa', 'Caixa da obra']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => { setAba(id); setFiltro('abertos') }}>{l}</button>)}</div>
        {aba !== 'caixa' && aba !== 'bancos' && !emp && <label className="linha"><input type="checkbox" checked={todas} onChange={(e) => setTodas(e.target.checked)} /> Todas as obras</label>}
        {aba !== 'caixa' && dados.emps.length > 0 && <label className="linha">Empresa <select value={emp} onChange={(e) => { setEmp(e.target.value); setSel({}) }} aria-label="Empresa do grupo"><option value="">por obra ou todas</option><option value="principal">Empresa principal (obras sem CNPJ próprio)</option>{dados.emps.map((x) => <option key={x.id} value={x.id}>{x.razao} · {x.cnpj}</option>)}</select></label>}</div>

      {aba === 'pagar' && <section className="bloco">
        <div className="bloco-topo"><h3>Contas a pagar {emp ? '· ' + nomeEmp : todas ? '· todas as obras' : '· ' + obra.codigo}</h3>
          <SelFiltro opcoes={[['abertos', 'Em aberto e programados'], ['programado', 'Só programados'], ['pendente_aprovacao', 'Pendentes de aprovação'], ['boleto_div', 'Boleto divergente'], ['projetado', 'Custo projetado'], ['pago', 'Pagos'], ['todos', 'Todos']]} />
          <button data-grava className="sec" onClick={novoAvulso}>+ Guia / título avulso</button><button data-grava className="sec" onClick={remessa}>Arquivo para o banco</button><label data-grava className="botao sec" style={{ cursor: 'pointer' }}>Ler retorno do banco<input type="file" accept=".ret,.rem,.txt" hidden onChange={abrirRetorno} aria-label="Arquivo de retorno do banco" /></label><button data-grava className="sec" disabled={!selecionados.length} onClick={boletoSelecionados} title="Marque os títulos que o boleto paga">Registrar boleto</button><button data-grava disabled={!selecionados.length} onClick={programar}>Programar {selecionados.length || ''} selecionado(s)</button></div>
        <div className="cartoes">
          <div className={'kpi' + (pagar.some((t) => emAberto(t) && t.vencimento < hoje) ? ' destaque' : '')}><span>Vencidos</span><b>{brl(soma(pagar.filter((t) => emAberto(t) && t.vencimento < hoje), (t) => t.valor))}</b></div>
          <div className="kpi"><span>Vencem em 7 dias</span><b>{brl(soma(pagar.filter((t) => emAberto(t) && t.vencimento >= hoje && t.vencimento <= mais(hoje, 7)), (t) => t.valor))}</b></div>
          <div className="kpi"><span>Agenda de hoje</span><b>{brl(soma(pagar.filter((t) => t.situacao === 'programado' && t.programado_para === hoje), (t) => t.valor))}</b><small>programado para {dataBR(hoje)}</small></div>
          <div className="kpi"><span>Pendente de aprovação</span><b>{brl(soma(pagar.filter((t) => t.situacao === 'pendente_aprovacao'), (t) => t.valor))}</b><small>ainda não pode ser pago</small></div>
        </div>
        {(() => { const div = dados.boletos.filter((b) => ['maior', 'menor'].includes(b.situacao) && titulosDe(b).some(emAberto)); return div.length > 0 && <p className="aviso"><b>{div.length} boleto(s) não fecham com a soma das ordens de compra</b>: {div.slice(0, 3).map((b) => `${b.favorecido || '—'} (boleto ${brl(b.valor)} × ordens ${brl(b.soma)})`).join('; ')}{div.length > 3 ? '…' : ''}. <button className="link" onClick={() => setFiltro('boleto_div')}>Ver esses títulos</button></p> })()}
        <p className="nota">Tudo o que aparece aqui nasceu de uma compra, medição, requisição, folha, recibo ou DGP já lançado nas outras telas, sem redigitar. Só pode ser programado ou pago o que já foi aprovado. Nota, boleto e fotos abrem com um clique, logo abaixo da descrição do lançamento; “Detalhes” mostra os dados bancários, os itens, as ordens de compra e a conferência do boleto.</p>
        <Linhas lista={filtrar(pagar)} />
      </section>}

      {aba === 'receber' && <section className="bloco">
        <div className="bloco-topo"><h3>Contas a receber {emp ? '· ' + nomeEmp : todas ? '· todas as obras' : '· ' + obra.codigo}</h3><SelFiltro opcoes={[['abertos', 'Em aberto'], ['previsto', 'Previsões (prévias)'], ['projetado', 'Faturamento projetado'], ['pago', 'Recebidos'], ['todos', 'Todos']]} /></div>
        <div className="cartoes">
          <div className="kpi"><span>NF emitidas a receber</span><b>{brl(soma(receber.filter((t) => t.situacao === 'aberto'), (t) => t.valor))}</b></div>
          <div className={'kpi' + (receber.some((t) => t.situacao === 'aberto' && t.vencimento < hoje) ? ' destaque' : '')}><span>Em atraso</span><b>{brl(soma(receber.filter((t) => t.situacao === 'aberto' && t.vencimento < hoje), (t) => t.valor))}</b></div>
          <div className="kpi"><span>Previsto (prévias de medição)</span><b>{brl(soma(receber.filter((t) => t.situacao === 'previsto'), (t) => t.valor))}</b></div>
          <div className="kpi"><span>Prazo médio de recebimento</span><b>{prazoMedio == null ? '—' : num(prazoMedio, 0) + ' dias'}</b><small>da NF ao crédito</small></div>
        </div>
        <p className="nota">A prévia do dia 1º entra como previsão. Com a NF emitida, vira título pelo valor líquido das retenções; informe-as em “Retenções”.</p>
        <Linhas lista={filtrar(receber)} rec />
        {prazos.length > 0 && <><h4>Prazo médio de recebimento por cliente e por obra</h4>
          <div className="rolagem"><table><thead><tr><th>Cliente</th><th>Obra</th><th className="dir">NF recebidas</th><th className="dir">Valor recebido</th><th className="dir">Prazo médio</th><th className="dir">Maior prazo</th></tr></thead>
            <tbody>{prazos.flatMap((p) => [<tr key={p.cli} className="nivel1"><td colSpan="2">{p.cli}</td><td className="dir">{p.n}</td><td className="dir">{brl(p.valor)}</td><td className="dir">{num(p.media, 0)} dias</td><td className="dir">{num(p.maior, 0)} dias</td></tr>,
              ...p.obras.map((x) => <tr key={p.cli + x.o}><td /><td>{cod(x.o)}</td><td className="dir">{x.n}</td><td className="dir">{brl(x.valor)}</td><td className="dir">{num(x.media, 0)} dias</td><td className="dir">{num(x.maior, 0)} dias</td></tr>)])}</tbody></table></div>
          <p className="nota">Dias entre a data da NF e o crédito, das medições já recebidas por inteiro{emp || !todas ? ' no filtro escolhido' : ''}. Recebimentos parciais não entram na conta.</p></>}
      </section>}

      {aba === 'fluxo' && <section className="bloco">
        <div className="bloco-topo"><h3>Fluxo de caixa previsto {emp ? '· ' + nomeEmp : todas ? '· consolidado' : '· ' + obra.codigo}</h3>
          <label className="linha"><input type="checkbox" checked={comProj} onChange={(e) => setComProj(e.target.checked)} aria-label="Incluir o projetado no saldo" /> Contar o projetado (faturamento e custo) no saldo</label>
          <select value={gran} onChange={(e) => setGran(e.target.value)} aria-label="Visão">{[['dia', 'Diário'], ['semana', 'Semanal'], ['mes', 'Mensal']].map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
          <button className="sec" onClick={() => window.print()}>Imprimir</button></div>
        <div className="cartoes">
          <div className="kpi destaque"><span>Saldo atual em bancos</span><b>{brl(saldoTotal)}</b><small>{dados.contas.filter((c) => c.ativo).length} conta(s)</small></div>
          <div className="kpi"><span>Recebido no mês</span><b>{brl(recMes)}</b></div><div className="kpi"><span>Pago no mês</span><b>{brl(pagosMes)}</b></div>
          <div className="kpi"><span>Menor saldo projetado</span><b className={Math.min(...fluxo.map((f) => f.acumPend)) < 0 ? 'neg' : ''}>{brl(Math.min(...fluxo.map((f) => f.acumPend)))}</b><small>contando as compras pendentes</small></div>
        </div>
        <div className="rolagem"><table>
          <thead><tr><th>Período</th><th className="dir">A receber (NF emitidas)</th><th className="dir">Previsto (prévias)</th><th className="dir">Faturamento projetado</th><th className="dir">A pagar (aprovado)</th><th className="dir">Custo projetado</th><th className="dir">Saldo projetado</th><th className="dir">Compras pendentes de aprovação</th><th className="dir">Saldo se forem aprovadas</th></tr></thead>
          <tbody>{fluxo.map((f) => <tr key={f.ini}><td>{rot(f)}</td><td className="dir pos">{cel(f, 'ent')}</td><td className="dir">{cel(f, 'prev')}</td><td className="dir" style={comProj ? null : { opacity: .5 }}>{cel(f, 'proj')}</td><td className="dir neg">{cel(f, 'sai')}</td><td className="dir neg" style={comProj ? null : { opacity: .5 }}>{cel(f, 'cproj')}</td>
            <td className={'dir ' + (f.acum < 0 ? 'neg' : '')}><b>{brl(f.acum)}</b></td><td className="dir">{cel(f, 'pend')}</td><td className={'dir ' + (f.acumPend < 0 ? 'neg' : '')}>{brl(f.acumPend)}</td></tr>)}</tbody>
        </table></div>
        <p className="nota">Parte do saldo atual das contas. O faturamento projetado é o dos meses que ainda não têm medição lançada, tirado da última projeção salva do ano ou, na falta dela, do planejamento aprovado; entra pelo valor bruto, sem retenções nem reajuste, na data em que a medição do mês seria recebida. O custo projetado é o custo previsto para o mês (mesma fonte) menos o que já foi lançado nele, porque o lançado já está no fluxo como título; sai no dia 15 do mês seguinte. Desmarque a opção para ver o saldo só com o que já está medido e lançado. Títulos vencidos e ainda em aberto entram no período atual. O saldo do banco é sempre o consolidado, mesmo filtrando uma obra.</p>
      </section>}

      {aba === 'bancos' && <>
        <section className="bloco"><div className="bloco-topo"><h3>Saldos</h3></div>
          <table><thead><tr><th>Conta</th><th>Banco</th><th className="dir">Saldo inicial</th><th>Desde</th><th className="dir">Saldo atual</th></tr></thead><tbody>
            {dados.contas.map((c) => <tr key={c.id}><td>{c.nome}{!c.ativo && <> <Selo>inativa</Selo></>}</td><td>{[c.banco, c.agencia, c.conta].filter(Boolean).join(' · ') || '—'}</td><td className="dir">{brl(c.saldo_inicial)}</td><td>{dataBR(c.data_saldo)}</td><td className={'dir ' + (saldo(c) < 0 ? 'neg' : '')}><b>{brl(saldo(c))}</b></td></tr>)}
            {!dados.contas.length && <tr><td colSpan="5" className="vazio">Nenhuma conta cadastrada.</td></tr>}
            {dados.contas.length > 1 && <tr className="total"><td colSpan="4">Total das contas ativas</td><td className="dir">{brl(saldoTotal)}</td></tr>}</tbody></table></section>
        <section className="bloco"><div className="bloco-topo"><h3>Realizado e projetado por banco</h3>
          <label className="linha">Mês <input type="month" value={mesBanco} onChange={(e) => e.target.value && setMesBanco(e.target.value)} aria-label="Mês do fluxo por banco" /></label></div>
          <div className="rolagem"><table><thead><tr><th>Conta</th><th className="dir">Saldo no início do mês</th><th className="dir">Recebido</th><th className="dir">Pago</th><th className="dir">Outros movimentos</th><th className="dir">Saldo no fim do mês</th><th className="dir">Programado a pagar</th><th className="dir">Programado a receber</th><th className="dir">Saldo projetado</th></tr></thead>
            <tbody>{porBanco.map((b) => <tr key={b.c.id}><td>{b.c.nome}</td><td className="dir">{brl(b.abre)}</td><td className="dir pos">{b.ent ? brl(b.ent) : ''}</td><td className="dir neg">{b.sai ? brl(b.sai) : ''}</td><td className="dir">{b.mvMes ? brl(b.mvMes) : ''}</td>
              <td className={'dir ' + (b.fecha < 0 ? 'neg' : '')}><b>{brl(b.fecha)}</b></td><td className="dir neg">{b.progSai ? brl(b.progSai) : ''}</td><td className="dir pos">{b.progEnt ? brl(b.progEnt) : ''}</td><td className={'dir ' + (b.proj < 0 ? 'neg' : '')}><b>{brl(b.proj)}</b></td></tr>)}
              {porBanco.length > 1 && <tr className="total"><td>Total</td>{['abre', 'ent', 'sai', 'mvMes', 'fecha', 'progSai', 'progEnt', 'proj'].map((k) => <td key={k} className="dir">{brl(soma(porBanco, (b) => b[k]))}</td>)}</tr>}
              {!porBanco.length && <tr><td colSpan="9" className="vazio">Nenhuma conta ativa.</td></tr>}</tbody></table></div>
          <p className="nota">Realizado: pagamentos e recebimentos baixados em cada conta no mês, mais tarifas e transferências. Projetado: o saldo do fim do mês menos o que está programado para pagar (e mais o programado para receber) naquela conta até o fim do mês. Título em aberto sem conta programada não entra aqui; aparece no fluxo de caixa. Os saldos e a conciliação consideram os títulos de todas as obras pagos ou programados em cada conta, qualquer que seja o filtro de obra.</p>
        </section>
        <Crud table="fin_contas" titulo="Contas bancárias" order="nome" podeExcluir={false} aoMudar={recarregar} cols={[{ k: 'nome', label: 'Nome da conta', req: true }, { k: 'banco', label: 'Banco' }, { k: 'banco_codigo', label: 'Código do banco (3 dígitos)', hide: true, dica: 'Ex.: 001, 237, 341. Necessário para o arquivo de pagamento.' }, { k: 'agencia', label: 'Agência (sem dígito)', hide: true }, { k: 'agencia_dv', label: 'Dígito da agência', hide: true }, { k: 'conta', label: 'Conta (sem dígito)', hide: true }, { k: 'conta_dv', label: 'Dígito da conta', hide: true },
          { k: 'empresa_cnpj_id', label: 'Empresa da conta (CNPJ)', type: 'select', hide: true, options: dados.emps.map((x) => ({ v: x.id, l: `${x.razao} · ${x.cnpj}` })), dica: 'Em branco = empresa principal. Usada no financeiro por empresa.' },
          { k: 'convenio', label: 'Convênio de pagamentos', hide: true, dica: 'Código informado pelo banco na contratação do serviço de pagamentos.' }, { k: 'titular_nome', label: 'Titular (razão social)', hide: true }, { k: 'titular_cnpj', label: 'CNPJ do titular', hide: true },
          { k: 'saldo_inicial', label: 'Saldo inicial', type: 'money', req: true, def: 0 }, { k: 'data_saldo', label: 'Data do saldo inicial', type: 'date', req: true, def: hojeISO, dica: 'O sistema soma pagamentos e recebimentos a partir desta data.' }, { k: 'ativo', label: 'Ativa', type: 'bool', def: true }]} />
        <section className="bloco">
          <div className="bloco-topo"><h3>Conciliação com o extrato</h3>
            <select value={contaExt} onChange={(e) => setContaExt(e.target.value)} aria-label="Conta do extrato"><option value="">Escolha a conta…</option>{optContas.map((c) => <option key={c.v} value={c.v}>{c.l}</option>)}</select>
            {contaExt && <label data-grava className="linha">Importar extrato OFX <input type="file" accept=".ofx,.qfx,.txt" onChange={(e) => { importar(e.target.files[0]); e.target.value = '' }} aria-label="Arquivo OFX" /></label>}</div>
          <p className="nota">O sistema sugere o pagamento ou recebimento de mesmo valor, na mesma conta, com até 3 dias de diferença. Quando um só débito do banco paga vários títulos (um boleto com várias ordens de compra, um lote de pagamentos), use “Vários títulos”: a soma das baixas marcadas tem de fechar com o valor do extrato. O que não é de obra (tarifa, transferência) pode virar movimento da conta.</p>
          {contaExt && <div className="rolagem"><table>
            <thead><tr><th>Data</th><th>Histórico do banco</th><th className="dir">Valor</th><th>Correspondência no sistema</th><th /></tr></thead>
            <tbody>{linhasExt.map((e) => { const s = !e.conciliado && sugestao(e)
              return <tr key={e.id}><td>{dataBR(e.data)}</td><td>{e.memo}</td><td className={'dir ' + (e.valor < 0 ? 'neg' : 'pos')}>{brl(e.valor)}</td>
                <td>{e.conciliado ? <><Selo tom="ok">conciliado</Selo>{refTxt(e) && <><br /><small className="nota">{refTxt(e)}</small></>}</> : s ? s.txt : <Selo tom="alerta">sem correspondência</Selo>}</td>
                <td className="acoes">{e.conciliado ? <button data-grava className="link" onClick={() => desfazer(e)}>Desfazer</button> : <>{s && <button data-grava className="link" onClick={() => conciliar(e, s)}>Conciliar</button>}<button data-grava className="link" onClick={() => setCv({ e, sug: s?.tipo === 'titulos' ? s.ids : s?.tipo === 'titulo' ? [s.id] : [] })}>Vários títulos</button><button data-grava className="link" onClick={() => virarMovimento(e)}>Lançar como movimento</button></>}</td></tr> })}
              {!linhasExt.length && <tr><td colSpan="5" className="vazio">Nenhum lançamento importado para esta conta.</td></tr>}</tbody></table></div>}
        </section>
        <Crud table="fin_movimentos" titulo="Movimentos que não são de obra (tarifas, transferências, aportes)" order="data" asc={false} podeEditar podeExcluir aoMudar={recarregar} cols={[
          { k: 'conta_id', label: 'Conta', type: 'select', req: true, options: optContas }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO },
          { k: 'tipo', label: 'Tipo', type: 'select', req: true, def: 'tarifa', options: [['tarifa', 'Tarifa bancária'], ['transferencia', 'Transferência'], ['aporte', 'Aporte / retirada'], ['rendimento', 'Rendimento'], ['outro', 'Outro']].map(([v, l]) => ({ v, l })) },
          { k: 'valor', label: 'Valor (negativo = saída)', type: 'money', req: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'criado_por', label: 'Lançado por', ro: true }]} />
      </>}

      {aba === 'caixa' && <section className="bloco">
        <div className="bloco-topo"><h3>Caixa da obra {obra.codigo}</h3>{dados.repor > 0.005 && <button data-grava onClick={gerarReposicao}>Gerar reposição de {brl(dados.repor)}</button>}</div>
        <div className="cartoes">
          <div className="kpi"><span>Fundo fixo</span><b>{brl(obra.caixa_fundo)}</b><small>definido em Cadastros → Obras</small></div>
          <div className={'kpi' + (dados.repor > 0.005 ? ' destaque' : '')}><span>Despesas a repor</span><b>{brl(dados.repor)}</b><small>gastas e ainda sem título de reposição</small></div>
          {dados.cx && <div className={'kpi' + (Number(dados.cx.aguardando) > 0.005 ? ' destaque' : '')}><span>Reposição aguardando pagamento</span><b>{brl(dados.cx.aguardando)}</b><small>título gerado, em contas a pagar</small></div>}
          {dados.cx && <div className="kpi"><span>Saldo em mãos na obra</span><b className={Number(dados.cx.saldo) < 0 ? 'neg' : ''}>{brl(dados.cx.saldo)}</b><small>entregue {brl(dados.cx.entregue)} − gasto {brl(dados.cx.gasto)}</small></div>}
        </div>
        <p className="nota">As pequenas despesas são lançadas pela obra em “Terceiros, caixa e ajustes”, com origem “Caixa da obra”, e já entram no custo. A reposição cria um título em contas a pagar e não gera custo de novo; quando o título é pago, o valor entra sozinho no dinheiro entregue à obra e o saldo em mãos volta ao fundo fixo.</p>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Descrição</th><th>Serviço</th><th>CC</th><th>Documento</th><th className="dir">Valor</th><th>Lançado por</th></tr></thead><tbody>
          {dados.caixa.map((l) => <tr key={l.id}><td>{dataBR(l.data)}</td><td>{l.descricao}</td><td>{l.servico}</td><td>{l.cc}</td><td>{l.ref || '—'}</td><td className="dir">{brl(l.valor)}</td><td>{l.criado_por_nome || '—'}</td></tr>)}
          {!dados.caixa.length && <tr><td colSpan="7" className="vazio">Nenhuma despesa de caixa lançada nesta obra.</td></tr>}</tbody></table></div>
      </section>}
      {bx && (() => { const rec = bx.t.tipo === 'receber'; const esp = bxEsperado(bx); const fecha = Math.abs(n2(bx.valor) - esp) <= 0.01
        const campo = (k, label, extra = {}) => <label><span>{label}</span><input type="number" step="any" min="0" value={bx[k]} onChange={(e) => bxMuda(k, e.target.value)} {...extra} /></label>
        return <Modal titulo={rec ? 'Registrar recebimento' : 'Registrar pagamento'} onClose={() => setBx(null)}>
          <form className="dialogo" style={{ width: 'auto' }} onSubmit={bxSalvar}>
            <p className="dialogo-msg">{bx.t.favorecido || ''} · {bx.t.documento || bx.t.descricao} · {brl(bx.t.valor)} · vencimento {dataBR(bx.t.vencimento)}</p>
            <div className="form" style={{ gridTemplateColumns: '1fr 1fr' }}>
              <label><span>{rec ? 'Data do crédito' : 'Data do pagamento'} *</span><input type="date" required max={hoje} value={bx.data} onChange={(e) => bxMuda('data', e.target.value)} /></label>
              <label><span>Conta bancária *</span><select required value={bx.conta} onChange={(e) => bxMuda('conta', e.target.value)}><option value="">—</option>{optContas.map((c) => <option key={c.v} value={c.v}>{c.l}</option>)}</select></label>
              {!rec && campo('juros', 'Juros (R$)')}{!rec && campo('multa', 'Multa (R$)')}
              {campo('desconto', rec ? 'Diferença / glosa no recebimento (R$)' : 'Desconto (R$)')}
              {campo('valor', (rec ? 'Valor recebido (R$)' : 'Valor pago (R$)') + ' *', { required: true })}
              <label><span>Forma</span><select value={bx.forma} onChange={(e) => bxMuda('forma', e.target.value)}><option value="">—</option>{[...FORMAS, ...(bx.forma && !FORMAS.some((f) => f.v === bx.forma) ? [{ v: bx.forma, l: bx.forma }] : [])].map((f) => <option key={f.v} value={f.v}>{f.l}</option>)}</select></label>
            </div>
            <p className={fecha ? 'nota' : 'erro'}>{rec ? `Título de ${brl(bx.t.valor)} − diferença = ${brl(esp)}.` : `Título de ${brl(bx.t.valor)} + juros e multa − desconto = ${brl(esp)}.`}
              {fecha ? ' O valor é recalculado quando você informa ' + (rec ? 'a diferença.' : 'juros, multa ou desconto.') : ` O valor informado não fecha com essa conta. Para ${rec ? 'receber' : 'pagar'} só uma parte, use “Parcial”.`}</p>
            <div className="form-acoes"><button type="button" className="sec" onClick={() => setBx(null)}>Cancelar</button><button data-grava className="confirma" disabled={!fecha}>{rec ? 'Registrar recebimento' : 'Registrar pagamento'}</button></div>
          </form></Modal> })()}
      {fx && <Modal titulo={fx.tit} onClose={() => setFx(null)} largo>
        <p className="nota">Títulos que formam este valor do fluxo. Os vencidos em aberto entram no período atual.</p>
        <div className="rolagem"><table><thead><tr><th>Data prevista</th><th>Descrição</th><th>Documento</th><th className="dir">Valor</th><th /></tr></thead>
          <tbody>{fx.itens.map((t) => <tr key={chave(t) + (t.vencimento || '')}><td>{dataBR(t.programado_para || t.vencimento)}{(t.programado_para || t.vencimento) < hoje && <> <Selo tom="alerta">vencido</Selo></>}</td><td>{t.descricao}</td><td>{t.documento || '—'}</td><td className="dir">{brl(t.valor)}</td>
            <td>{ehReal(t) && <button className="link" onClick={() => { setFx(null); setDet(chave(t)) }}>Detalhes</button>}</td></tr>)}</tbody>
          <tfoot><tr><td colSpan={3}>{fx.itens.length} título(s)</td><td className="dir"><b>{brl(soma(fx.itens, (t) => t.valor))}</b></td><td /></tr></tfoot></table></div>
      </Modal>}
      {tDet && <DetalheTitulo t={tDet} x={ctx(tDet)} ordensDe={ordensDe} titulosDe={titulosDe} aoMudar={recarregar} onClose={() => setDet(null)} aoBoleto={(b) => abrirBoleto(b, grupoDe(tDet))} aoProgramar={programarBoleto}
        rotulos={{ origem: rotOrigem, obra: (t) => cod(t.obra_id), situacao: (t) => (t.tipo === 'receber' && t.situacao === 'pago' ? 'Recebido' : SIT[t.situacao][0]) + (t.situacao === 'programado' ? ` para ${dataBR(t.programado_para)} · ${nomeConta(t.conta_id)}${t.forma ? ' · ' + t.forma : ''}` : t.situacao === 'pago' ? ` em ${dataBR(t.pago_em)}${t.conta_id ? ' · ' + nomeConta(t.conta_id) : ''}` : '') }} />}
      {bol && <BoletoForm {...bol} tolerancia={Math.max(Number(regra('boleto_tolerancia', 0)) || 0, 0)} ordensDe={ordensDe} aoSalvar={() => { setBol(null); setSel({}); recarregar() }} onClose={() => setBol(null)} />}
      {cv && <ConciliarVarios e={cv.e} candidatos={baixasLivres(cv.e)} sugeridos={cv.sug} aoSalvar={() => { setCv(null); recarregar() }} onClose={() => setCv(null)} />}
      {rem && <Modal titulo="Arquivo de pagamento ao banco" onClose={() => setRem(null)} largo>
        {rem.arq ? <p><b>{rem.arq.nome}</b> baixado · arquivo nº {rem.sequencial} da conta {rem.conta.nome} · {rem.arq.pagamentos} pagamento(s) em {rem.arq.lotes} lote(s) · <b>{brl(rem.arq.total)}</b> · pagamento em {dataBR(rem.data)}</p>
          : <p className="erro">Nenhum pagamento pôde entrar no arquivo para {dataBR(rem.data)} nesta conta. Nada foi gerado.</p>}
        {rem.arq && <><table><thead><tr><th>Favorecido</th><th>Referência</th><th>Banco</th><th>Tipo</th><th className="dir">Valor</th></tr></thead>
          <tbody>{rem.linhas.map((l, i) => <tr key={i}><td>{l.nome}</td><td>{l.ref}</td><td>{{ 45: 'PIX · ' + ({ cpf_cnpj: 'CPF/CNPJ', telefone: 'telefone', email: 'e-mail', aleatoria: 'chave aleatória' }[l.pix_tipo] || ''), '01': l.banco + ' · crédito em conta', 41: l.banco + ' · TED' }[formaDe(l, rem.conta.banco)]}</td><td>{l.servico === '30' ? 'Salários' : 'Fornecedores'}</td><td className="dir">{brl(l.valor)}</td></tr>)}</tbody></table>
          <p className="aviso">Envie o arquivo pelo internet banking da empresa. O layout é o padrão FEBRABAN (CNAB 240); cada banco homologa o arquivo antes do primeiro uso e pode pedir ajustes. Depois que o banco confirmar os pagamentos, dê a baixa dos títulos aqui.</p></>}
        {rem.fora.length > 0 && <><h4>Ficaram fora do arquivo</h4>
          <table><thead><tr><th>Título</th><th className="dir">Valor</th><th>Motivo</th></tr></thead>
            <tbody>{rem.fora.map((f, i) => <tr key={i}><td>{f.descricao}</td><td className="dir">{brl(f.valor)}</td><td>{f.motivo}</td></tr>)}</tbody></table>
          {rem.fora.some((f) => f.reenviar) && <p className="aviso">Há pagamento que já foi em um arquivo anterior e o banco não rejeitou. Reenvie só se o arquivo anterior não chegou a ser transmitido ao banco, para não pagar duas vezes.{' '}
            <button data-grava className="link" onClick={async () => (await confirmar(`Gerar um novo arquivo incluindo de novo ${rem.fora.filter((f) => f.reenviar).length} pagamento(s) já enviado(s)? Se o arquivo anterior foi transmitido, o banco pode pagar em dobro.`, { titulo: 'Reenviar pagamentos', ok: 'Reenviar', perigo: true })) && gerarRemessa(rem.contaId, rem.data, true)}>Reenviar os já enviados</button></p>}</>}
        <div className="form-acoes"><button onClick={() => setRem(null)}>Fechar</button></div>
      </Modal>}
      {ret && <Modal titulo={'Retorno do banco · ' + ret.nome} onClose={() => setRet(null)} largo>
        <p>{ret.empresa} · banco {ret.banco} · arquivo nº {ret.sequencial}{ret.gerado ? ' · gerado em ' + dataBR(ret.gerado) : ''} · <b>{ret.pagamentos.length}</b> pagamento(s):{' '}
          <Selo tom="ok">{ret.pagamentos.filter((p) => p.situacao === 'pago').length} pago(s) · {brl(soma(ret.pagamentos.filter((p) => p.situacao === 'pago'), (p) => p.valor))}</Selo>{' '}
          <Selo tom="ruim">{ret.pagamentos.filter((p) => p.situacao === 'rejeitado').length} rejeitado(s)</Selo> <Selo tom="alerta">{ret.pagamentos.filter((p) => p.situacao === 'agendado').length} agendado(s)</Selo></p>
        {!ret.res && <label className="linha">Conta que pagou <select value={ret.conta} onChange={(e) => setRet({ ...ret, conta: e.target.value })} aria-label="Conta do retorno"><option value="">—</option>{optContas.map((c) => <option key={c.v} value={c.v}>{c.l}</option>)}</select></label>}
        <div className="rolagem" style={{ maxHeight: 380 }}><table>
          <thead><tr><th>Favorecido</th><th>Data</th><th className="dir">Valor</th><th>O que o banco informou</th>{ret.res && <th>O que o sistema fez</th>}</tr></thead>
          <tbody>{ret.pagamentos.map((p, i) => { const x = ret.res?.[i]; const R = { baixado: ['Baixado', 'ok'], ja_pago: ['Já estava baixado', ''], rejeitado: ['Sem baixa: rejeitado', 'ruim'], agendado: ['Sem baixa: só agendado', 'alerta'], nao_encontrado: ['Não localizado', 'ruim'], folha_parcial: ['Folha não baixada', 'alerta'], erro: ['Erro na baixa', 'ruim'] }[x?.resultado] || ['—', '']
            return <tr key={i}><td>{p.nome}</td><td>{dataBR(p.data)}</td><td className="dir">{brl(p.valor)}</td><td><Selo tom={p.situacao === 'pago' ? 'ok' : p.situacao === 'rejeitado' ? 'ruim' : 'alerta'}>{p.situacao}</Selo> {p.motivo}</td>
              {ret.res && <td><Selo tom={R[1]}>{R[0]}</Selo>{['nao_encontrado', 'folha_parcial', 'erro', 'ja_pago'].includes(x?.resultado) && <><br /><small className="nota">{x.detalhe}</small></>}</td>}</tr> })}</tbody>
        </table></div>
        {!ret.res ? <p className="nota">Ao aplicar, só os pagamentos que o banco confirmou como pagos e que saíram de um arquivo gerado por esta conta são baixados, pela data e pelo valor informados. Rejeitados e agendados continuam programados. A folha só é baixada quando todos os salários do arquivo foram pagos.</p>
          : ret.res.some((x) => x.resultado === 'rejeitado') && <p className="aviso">Há pagamento rejeitado pelo banco: corrija o cadastro do favorecido e inclua o título em um novo arquivo.</p>}
        <div className="form-acoes"><button className="sec" onClick={() => setRet(null)}>Fechar</button>{!ret.res && <button data-grava disabled={!ret.conta} onClick={aplicarRetorno}>Aplicar baixas</button>}</div>
      </Modal>}
    </>
  )
}
