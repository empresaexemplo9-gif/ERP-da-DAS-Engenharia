import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, brl, num, pct, soma, Selo, MESES, tentar, dataHora, dataBR, Carregando, confirmar, perguntar, avisar } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'

const TOM = { rascunho: 'alerta', enviado: 'azul', aprovado: 'ok' }
const ROT = { rascunho: 'Rascunho', enviado: 'Aguardando diretor', aprovado: 'Aprovado e congelado' }

// resumo de um planejamento: custo por serviço e CC, com adm. central e impostos sobre o faturamento
// parâmetros técnicos do plano: [chave, rótulo, padrão]; as fichas do apontador nascem com eles
export const PARAMS = [['densidade_cbuq', 'Densidade do CBUQ (t/m³)', 2.375], ['esp_cbuq_cm', 'Espessura de projeto do CBUQ (cm)', ''], ['tol_esp_cm', 'Tolerância de espessura (cm)', 0.5],
  ['teor_cap_pct', 'Teor de CAP de projeto (%)', ''], ['teor_cap_b_pct', 'Teor de CAP · faixa B (%)', ''], ['teor_cap_c_pct', 'Teor de CAP · faixa C (%)', ''], ['taxa_imprimacao', 'Taxa de imprimação / pintura (L/m²)', ''], ['taxa_brita_tsd', 'Taxa de brita do TSD (kg/m²)', ''], ['taxa_emulsao_tsd', 'Taxa de emulsão do TSD (L/m²)', ''],
  ['densidade_micro', 'Densidade do micro (t/m³)', 2.2], ['esp_micro_mm', 'Espessura de projeto do micro (mm)', ''], ['preco_diesel', 'Preço do diesel (R$ por litro)', '']]

const SETORES = ['ADM', 'CHF', 'ALMOX', 'CTL', 'TOP', 'LAB', 'OFC', 'FIS', 'CIPA', 'TERRAP']
const PASSOS = [[1, 'Dados e parâmetros'], [2, 'Plano de ataque'], [3, 'Equipamentos', 'equipamento'], [4, 'Equipe', 'mao_de_obra'], [5, 'Materiais', 'material'], [6, 'Terceiros e fretes', 'terceiro'], [7, 'Mobilização', 'outro'], [8, 'Setores indiretos', ''],
  [9, 'Resumo de custos'], [10, 'Custo unitário × preço'], [11, 'Distribuição mensal']]

export function resumir(pl, servs, recs) {
  const fat = soma(servs, (s) => s.faturamento)
  const linhas = {}
  for (const r of recs) { const k = r.servico + '|' + r.cc; linhas[k] = (linhas[k] || 0) + Number(r.custo_total) }
  if (fat) {
    if (pl.adm_central_pct) linhas['C.INDIRETO|CC0028'] = (linhas['C.INDIRETO|CC0028'] || 0) + fat * pl.adm_central_pct / 100
    if (pl.imposto_pct) linhas['C.INDIRETO|CC0030'] = (linhas['C.INDIRETO|CC0030'] || 0) + fat * pl.imposto_pct / 100
  }
  const custo = soma(Object.values(linhas), (v) => v)
  return { fat, custo, linhas, resultado: fat - custo, margem: fat ? (fat - custo) / fat * 100 : null }
}

export default function Planejamento() {
  const { obra, eh, servicos, ccs } = useApp()
  const [ano, setAno] = useState(new Date().getFullYear())
  const [sel, setSel] = useState(null); const [comp, setComp] = useState(''); const [servSel, setServSel] = useState(null); const [tipoRec, setTipoRec] = useState(''); const [vRec, setVRec] = useState(0)
  const { dados, erro, recarregar } = useDados(async () => {
    const planos = await q(sb.from('planejamentos').select('*').eq('obra_id', obra.id).eq('ano', ano).order('versao'))
    const ids = planos.map((p) => p.id)
    const [servs, recs, dist, extra, ord, eqs, funs, inss] = ids.length ? await Promise.all([
      q(sb.from('v_plan_servicos').select('*').in('plan_id', ids)), todos(() => sb.from('v_plan_recursos').select('*').in('plan_id', ids).order('id')),
      todos(() => sb.from('plan_dist').select('*, plan_servicos!inner(plan_id)').in('plan_servicos.plan_id', ids).order('plan_servico_id').order('mes')),
      todos(() => sb.from('plan_recursos').select('id, setor, consumo_lh, garantia_h, locacao, he_dia, origem_id, auto, plan_servicos!inner(plan_id)').in('plan_servicos.plan_id', ids).order('id')),
      q(sb.from('plan_servicos').select('id, ordem').in('plan_id', ids)),
      // cadastros de onde o engenheiro puxa os valores de cada recurso (passos 3, 4 e 5)
      sb.from('equipamentos').select('id, codigo, descricao, valor, valor_unidade, garantia_horas, medidor, consumo_padrao').eq('obra_id', obra.id).eq('ativo', true).order('codigo').then((r) => r.data || []),
      sb.from('funcoes').select('id, nome, salario_ref').order('nome').then((r) => r.data || []),
      sb.from('insumos').select('id, codigo, descricao, unidade, cc').order('descricao').then((r) => r.data || []),
    ]) : [[], [], [], [], [], [], [], []]
    const ordem = Object.fromEntries(ord.map((x) => [x.id, x.ordem]))
    const ex = Object.fromEntries(extra.map((x) => [x.id, x]))
    return { planos, servs: servs.map((s) => ({ ...s, ordem: Number(ordem[s.id]) || 0 })), recs: recs.map((r) => ({ ...r, ...(ex[r.id] ? { setor: ex[r.id].setor, consumo_lh: ex[r.id].consumo_lh, garantia_h: ex[r.id].garantia_h, locacao: ex[r.id].locacao, he_dia: ex[r.id].he_dia, origem_id: ex[r.id].origem_id, auto: ex[r.id].auto } : {}) })), dist, eqs, funs, inss }
  }, [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />

  const pl = dados.planos.find((p) => p.id === sel) || dados.planos.find((p) => p.status === 'aprovado') || dados.planos[dados.planos.length - 1]
  const edita = eh('diretor', 'engenheiro') && pl?.status === 'rascunho'
  const servs = pl ? dados.servs.filter((s) => s.plan_id === pl.id).sort((a, b) => (a.ordem || 9999) - (b.ordem || 9999) || a.servico.localeCompare(b.servico)) : []   // na ordem de ataque; sem ordem, por código
  const recs = pl ? dados.recs.filter((r) => r.plan_id === pl.id) : []
  const res = pl ? resumir(pl, servs, recs) : null
  const outro = dados.planos.find((p) => p.id === comp)
  const resOutro = outro ? resumir(outro, dados.servs.filter((s) => s.plan_id === outro.id), dados.recs.filter((r) => r.plan_id === outro.id)) : null
  const serv = servs.find((s) => s.id === servSel)
  const servDireto = serv && serv.servico !== 'C.INDIRETO'

  const novo = () => tentar(async () => {
    const versao = Math.max(0, ...dados.planos.map((p) => p.versao)) + 1
    const imp = await sb.rpc('imposto_pct', { p_obra: obra.id, p_data: `${ano}-01-01` }).then((x) => Number(x.data) || 0, () => 0)   // custo de emissão de NF: nasce com a alíquota do módulo de impostos
    const r = await q(sb.from('planejamentos').insert({ obra_id: obra.id, ano, versao, nome: versao === 1 ? 'Proposta inicial' : 'Versão ' + versao, ...(imp > 0 ? { imposto_pct: imp } : {}) }).select().single())
    setSel(r.id)
  }, recarregar)
  // serviço com custo e sem faturamento: depois de aprovado o plano não muda mais, então avisa antes de enviar
  const enviar = async () => { const sem = servs.filter((s) => s.servico !== 'C.INDIRETO' && Number(s.custo_total) > 0 && !(Number(s.faturamento) > 0)).map((s) => s.servico)
    if (sem.length && !(await confirmar(`Sem faturamento no plano: ${sem.join(', ')}. Depois de aprovado, o planejamento fica congelado e as comparações do ano (RD e projeção) usam esse valor. Se esses serviços são medidos no contrato, use “Puxar faturamento do contrato” antes de enviar.`, { titulo: 'Serviço com custo e sem faturamento', ok: 'Enviar assim mesmo', perigo: true }))) return
    acao('enviar') }
  const acao = async (a, msg) => { if (!msg || await confirmar(msg, { titulo: 'Aprovar planejamento', ok: 'Aprovar e congelar' })) tentar(() => q(sb.rpc('plan_transicao', { p_id: pl.id, p_acao: a })), recarregar) }
  const duplicar = async () => { const r = await perguntar('Duplicar versão', [{ k: 'nome', label: 'Nome da nova versão', req: true, def: pl.nome + ' (cópia)' }], { msg: 'A cópia nasce como rascunho editável; a versão original não é alterada.', ok: 'Duplicar' })
    if (r) tentar(async () => { const id = await q(sb.rpc('plan_duplicar', { p_id: pl.id, p_nome: r.nome })); setSel(id) }, recarregar) }
  const excluir = async () => { const m = await pedirMotivo('Este rascunho de planejamento será excluído com todos os serviços e recursos.', 'Excluir rascunho'); m && tentar(() => excluirMotivo('planejamentos', pl.id, m), () => { setSel(null); recarregar() }) }
  // diesel e lubrificante são calculados pela linha do equipamento (consumo em L/h × horas por dia) com o preço do diesel do plano
  const sincDiesel = async () => { const n = Number(await q(sb.rpc('plan_diesel_sincronizar', { p_plan: pl.id }))) || 0; if (n) setVRec((x) => x + 1); return n }
  const param = (k, v) => tentar(async () => { await q(sb.from('planejamentos').update({ [k]: k === 'nome' ? v : k === 'mes_inicio' && String(v).trim() === '' ? null : Number(v) }).eq('id', pl.id)); if (k === 'lubrificante_pct') await sincDiesel() }, recarregar)
  // faturamento = saldo a medir do contrato × preço reajustado, com os arredondamentos da medição (calculado no banco)
  const puxarFat = async () => { const r = await perguntar('Puxar faturamento do contrato', [{ k: 'base', label: 'Quantidade usada', req: true, def: 'saldo', options: [{ v: 'saldo', l: 'Saldo a medir do contrato' }, { v: 'plano', l: 'Quantidade planejada do serviço' }] }], { msg: 'Preço reajustado, menos o deságio. Pela quantidade planejada vale para serviço com um único item do contrato na mesma unidade; nos demais continua o saldo a medir.', ok: 'Puxar' }); if (!r) return
    tentar(async () => { const v = await q(sb.rpc('plan_faturamento', { p_plan: pl.id, p_base: r.base })); avisar(`Faturamento do plano: ${brl(v)}.`, 'ok') }, recarregar) }
  const distribuir = async () => (await confirmar('Cada serviço com mês de início é distribuído pelos meses conforme os dias corridos (30 por mês): percentual de custo, de faturamento, quantidade física e dias trabalhados. A distribuição digitada desses serviços é substituída.', { titulo: 'Distribuir pelos meses', ok: 'Distribuir' })) &&
    tentar(async () => { const n = await q(sb.rpc('plan_distribuir', { p_plan: pl.id })); avisar(n ? `${n} serviço(s) distribuído(s).` : 'Nenhum serviço tem mês de início e produção por dia. Informe-os no plano de ataque.', n ? 'ok' : 'alerta') }, recarregar)
  const doSaldo = async () => (await confirmar(`Cria um rascunho para ${ano} a partir do plano aprovado mais recente de ano anterior: cada serviço entra com a quantidade que ainda falta medir no contrato e o faturamento desse saldo (preço reajustado pelo último índice lançado até janeiro, com o deságio), com os mesmos recursos e preços para você atualizar.`, { titulo: `Planejamento de ${ano} pelo saldo`, ok: 'Criar' })) &&
    tentar(async () => { const id = await q(sb.rpc('plan_do_saldo', { p_obra: obra.id, p_ano: ano })); setSel(id)
      const obs = (await sb.from('planejamentos').select('obs').eq('id', id).single()).data?.obs || ''; const i = obs.indexOf('Mantidos com a quantidade')
      if (i >= 0) avisar(obs.slice(i) + ' Confira a quantidade desses serviços no plano de ataque.', 'alerta') }, recarregar)
  // geradores de linhas de recurso com as regras de cálculo do planejamento (4.2)
  const gerar = async (tipo) => {
    const P = { diesel: ['Diesel e lubrificante de um equipamento', [['desc', 'Equipamento', 'text'], ['qtd', 'Quantidade de equipamentos', 'number', 1], ['lh', 'Consumo (L/h)', 'number'], ['hd', 'Horas por dia', 'number', 8], ['preco', 'Preço do litro (R$)', 'number']]],
      he: ['Salário, horas extras e leis sociais de uma função', [['func', 'Função do cadastro', 'text', '', dados.funs.map((f) => ({ v: f.id, l: f.nome + (Number(f.salario_ref) > 0 ? ` · ${brl(f.salario_ref)}` : '') })), 'Traz o nome e o salário de referência do cadastro de funções.', true],
        ['desc', 'Função (se não estiver no cadastro)', 'text', '', null, null, true], ['qtd', 'Quantidade de pessoas', 'number', 1], ['sal', 'Salário mensal (R$)', 'number', '', null, 'Em branco: usa o salário de referência da função escolhida.', true],
        ['modo', 'Horas extras informadas', 'text', 'dia', [{ v: 'dia', l: 'Por dia trabalhado' }, { v: 'mes', l: 'Por mês' }]], ['he', 'Horas extras por pessoa (no dia ou no mês, conforme acima)', 'number', 2], ['meses', 'Meses no serviço', 'number', 1]]],
      frete: ['Frete de material (distância × preço, com DT mínima)', [['desc', 'Material transportado', 'text'], ['taxa', 'Quantidade transportada por unidade de serviço (t ou m³)', 'number', 1], ['dt', 'Distância de transporte (km)', 'number'], ['dtmin', 'DT mínima paga (km, 0 = não há)', 'number', 0], ['preco', 'Preço por t·km ou m³·km (R$)', 'number'], ['fixo', 'Parcela fixa por t ou m³ (R$, 0 = não há)', 'number', 0]]],
      mob: ['Mobilização e desmobilização', [['desc', 'O que será mobilizado (equipamentos, usina, canteiro, pessoal)', 'text'], ['viagens', 'Viagens de prancha na mobilização', 'number', 0], ['pviagem', 'Preço de cada viagem de prancha (R$)', 'number', 0],
        ['mob', 'Demais custos da mobilização (R$)', 'number', 0, null, 'Transporte de usina, montagem de canteiro, passagens: o que não é viagem de prancha.'], ['vdesmob', 'Viagens de prancha na desmobilização', 'number', 0], ['desmob', 'Demais custos da desmobilização (R$)', 'number', 0]]],
      loc: ['Locação com garantia mínima de horas', [['desc', 'Equipamento', 'text'], ['qtd', 'Quantidade', 'number', 1], ['vh', 'Valor da hora (R$)', 'number'], ['hd', 'Horas por dia', 'number', 8], ['gar', 'Garantia mínima (h/mês)', 'number', 200], ['meses', 'Meses no serviço', 'number', 1]]] }[tipo]
    const r = await perguntar(P[0], P[1].map(([k, label, type, def, options, dica, opc]) => ({ k, label, type, req: !opc, def: def == null ? '' : String(def), ...(options ? { options } : {}), ...(dica ? { dica } : {}) })), { ok: 'Gerar linhas' })
    if (!r) return
    if (tipo === 'he') { const f = dados.funs.find((x) => x.id === r.func); r.desc = r.desc || f?.nome || ''; if (r.sal === '' && f && Number(f.salario_ref) > 0) r.sal = f.salario_ref
      if (!r.desc) return avisar('Escolha a função do cadastro ou escreva o nome dela.', 'erro'); if (!(Number(r.sal) > 0)) return avisar('Informe o salário mensal: a função escolhida não tem salário de referência no cadastro.', 'erro') }
    const n = (k) => Number(r[k]) || 0; const L = (o) => ({ plan_servico_id: serv.id, meses: 1, coef: 1, ...o })
    const direto = ccs.find((c) => c.codigo === (serv.servico === 'C.INDIRETO' ? 'CC0001' : 'CC0031'))?.codigo || ccs[0].codigo
    const ccDe = (alvo) => (ccs.some((c) => c.codigo === alvo) ? alvo : 'CC0026')   // diesel em CC0035, lubrificante em CC0037; no indireto, combustível e lubrificantes dos veículos de apoio (CC0005)
    const linhas = tipo === 'diesel' ? [
      L({ tipo: 'material', cc: ccDe(serv.servico === 'C.INDIRETO' ? 'CC0005' : 'CC0035'), descricao: `Diesel · ${r.desc}`, base: 'dia', quantidade: n('qtd'), coef: n('lh') * n('hd'), preco: n('preco') }),
      L({ tipo: 'material', cc: ccDe(serv.servico === 'C.INDIRETO' ? 'CC0005' : 'CC0037'), descricao: `Lubrificante (${num(pl.lubrificante_pct)}% do diesel) · ${r.desc}`, base: 'dia', quantidade: n('qtd'), coef: n('lh') * n('hd'), preco: Math.round(n('preco') * pl.lubrificante_pct * 100) / 10000 })]
      : tipo === 'he' ? (() => { const he = n('sal') / 220 * 1.5 * n('he') * (1 + 1 / 6); const enc = serv.servico === 'C.INDIRETO' ? 'CC0002' : 'CC0032'
        // horas extras por dia trabalhado (custo por dia) ou por mês (custo mensal, como o salário); nos dois casos o quadro de HE por mês recebe as horas por dia
        const porMes = r.modo === 'mes'; const heBase = porMes ? { base: 'mes', meses: n('meses'), he_dia: Math.round(n('he') * (pl.fator_dias || 1) / 30 * 10000) / 10000 } : { base: 'dia', he_dia: n('he') }; return [
        L({ tipo: 'mao_de_obra', cc: direto, descricao: `Salário · ${r.desc}`, base: 'mes', quantidade: n('qtd'), preco: n('sal'), meses: n('meses') }),
        ...(n('he') > 0 ? [L({ tipo: 'mao_de_obra', cc: direto, descricao: `Horas extras com DSR (${num(n('he'))} h/${porMes ? 'mês' : 'dia'} a 50% + 1/6) · ${r.desc}`, quantidade: n('qtd'), preco: Math.round(he * 100) / 100, ...heBase })] : []),
        L({ tipo: 'mao_de_obra', cc: enc, descricao: `Leis sociais (${num(pl.leis_sociais_pct)}%) sobre o salário · ${r.desc}`, base: 'mes', quantidade: n('qtd'), preco: Math.round(n('sal') * pl.leis_sociais_pct) / 100, meses: n('meses') }),
        ...(n('he') > 0 ? [L({ tipo: 'mao_de_obra', cc: enc, descricao: `Leis sociais (${num(pl.leis_sociais_pct)}%) sobre as horas extras · ${r.desc}`, quantidade: n('qtd'), preco: Math.round(he * pl.leis_sociais_pct) / 100, base: heBase.base, ...(porMes ? { meses: n('meses') } : {}) })] : [])] })()
      : tipo === 'frete' ? (() => { const dt = Math.max(n('dt'), n('dtmin')); return [
        L({ tipo: 'terceiro', cc: ccs.some((c) => c.codigo === 'CC0038') ? 'CC0038' : 'CC0047', descricao: `Frete · ${r.desc} (DT ${num(dt)} km${n('dtmin') > n('dt') ? ', mínima' : ''})`, base: 'unidade', quantidade: n('taxa'), coef: dt, preco: n('preco') }),
        ...(n('fixo') > 0 ? [L({ tipo: 'terceiro', cc: ccs.some((c) => c.codigo === 'CC0038') ? 'CC0038' : 'CC0047', descricao: `Frete · parcela fixa · ${r.desc}`, base: 'unidade', quantidade: n('taxa'), coef: 1, preco: n('fixo') })] : [])] })()
      : tipo === 'mob' ? (() => { const alvo = serv.servico === 'C.INDIRETO' ? 'CC0014' : 'CC0046'; const cc = ccs.some((c) => c.codigo === alvo) ? alvo : direto
        const M = (descricao, quantidade, preco) => L({ tipo: 'outro', cc, descricao, base: 'mes', quantidade, preco, meses: 1 }); return [
        ...(n('viagens') > 0 && n('pviagem') > 0 ? [M(`Mobilização · ${r.desc} · viagens de prancha`, n('viagens'), n('pviagem'))] : []),
        ...(n('mob') > 0 ? [M(`Mobilização · ${r.desc}`, 1, n('mob'))] : []),
        ...(n('vdesmob') > 0 && n('pviagem') > 0 ? [M(`Desmobilização · ${r.desc} · viagens de prancha`, n('vdesmob'), n('pviagem'))] : []),
        ...(n('desmob') > 0 ? [M(`Desmobilização · ${r.desc}`, 1, n('desmob'))] : [])] })()
      : (() => { const hMes = n('hd') * 30 / (pl.fator_dias || 1); const pago = Math.max(hMes, n('gar')); return [
        L({ tipo: 'equipamento', cc: 'CC0033', descricao: `Locação · ${r.desc} (${num(pago)} h/mês: maior entre ${num(hMes)} h previstas e ${num(n('gar'))} h de garantia)`, base: 'mes', quantidade: n('qtd'), preco: Math.round(pago * n('vh') * 100) / 100, meses: n('meses') })] })()
    if (!linhas.length) return avisar('Nada a gerar: informe as viagens de prancha com o preço da viagem ou os demais custos.', 'erro')
    tentar(() => q(sb.from('plan_recursos').insert(linhas)), () => { setVRec((x) => x + 1); recarregar() }, `${linhas.length} linha(s) de recurso gerada(s). Confira o centro de custo de cada uma.`)
  }
  const puxarImposto = () => tentar(async () => { const v = await q(sb.rpc('imposto_pct', { p_obra: obra.id, p_data: `${ano}-01-01` })); await q(sb.from('planejamentos').update({ imposto_pct: Number(v) }).eq('id', pl.id)) }, recarregar, 'Alíquota atualizada pelo módulo de impostos.')
  // os 11 passos da especificação (4.1), na ordem das abas da planilha; os passos 3 a 8 abrem os recursos do serviço
  const irPasso = (n, tipo) => { let alvo = 'passo-' + n
    if (tipo !== undefined) { const s = n === 8 ? servs.find((x) => x.servico === 'C.INDIRETO') : (serv && serv.servico !== 'C.INDIRETO' ? serv : servs.find((x) => x.servico !== 'C.INDIRETO'))
      if (!s) return avisar(n === 8 ? 'Inclua o serviço C.INDIRETO no plano de ataque (passo 2) para lançar os setores indiretos.' : 'Inclua primeiro um serviço no plano de ataque (passo 2).', 'alerta')
      setServSel(s.id); setTipoRec(tipo); alvo = 'passo-recursos' }
    setTimeout(() => document.getElementById(alvo)?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 80) }
  const distDe = (sid, mes) => dados.dist.find((d) => d.plan_servico_id === sid && d.mes === mes) || { pct_custo: 0, pct_fat: 0 }
  // grava só o percentual digitado: quem passa de um campo ao outro com Tab não sobrescreve o vizinho ainda em gravação
  const gravarDist = (sid, mes, campo, v) => { const s = servs.find((x) => x.id === sid); const p = Number(v) || 0
    const fis = campo === 'pct_custo' && s && Number(s.producao_dia) > 0 ? { qtd_fisica: Math.round(Number(s.quantidade) * p * 100) / 10000, dias_trab: Math.round(Number(s.dias_trab) * p * 100) / 10000 } : {}   // físico e dias do mês seguem o % digitado
    return tentar(() => q(sb.from('plan_dist').upsert({ plan_servico_id: sid, mes, [campo]: p, ...fis }, { onConflict: 'plan_servico_id,mes' })), recarregar) }
  const mensal = MESES.map((_, i) => ({
    custo: soma(servs, (s) => s.custo_total * distDe(s.id, i + 1).pct_custo / 100) + soma(servs, (s) => s.faturamento * distDe(s.id, i + 1).pct_fat / 100) * ((pl?.adm_central_pct || 0) + (pl?.imposto_pct || 0)) / 100,
    fat: soma(servs, (s) => s.faturamento * distDe(s.id, i + 1).pct_fat / 100),
  }))

  return (
    <>
      <section className="bloco">
        <div className="bloco-topo">
          <h3>Planejamentos de {obra.codigo}</h3>
          <label className="linha">Ano <input type="number" value={ano} onChange={(e) => { setAno(Number(e.target.value)); setSel(null) }} style={{ width: 90 }} /></label>
          {eh('diretor', 'engenheiro') && <><button data-grava className="sec" onClick={doSaldo}>Criar pelo saldo do contrato</button><button data-grava onClick={novo}>+ Nova versão em branco</button></>}
        </div>
        <table><thead><tr><th>Versão</th><th>Nome</th><th>Situação</th><th>Aprovação</th><th /></tr></thead><tbody>
          {dados.planos.map((p) => <tr key={p.id} className="clicavel" onClick={() => { setSel(p.id); setServSel(null) }}>
            <td>{p.id === pl?.id ? '▸ ' : ''}v{p.versao}</td><td>{p.nome}</td><td><Selo tom={TOM[p.status]}>{ROT[p.status]}</Selo></td>
            <td>{p.aprovado_em ? `${p.aprovado_por} em ${dataHora(p.aprovado_em)}` : '—'}</td><td className="acoes">Abrir</td></tr>)}
          {!dados.planos.length && <tr><td colSpan="5" className="vazio">Nenhum planejamento para {ano}.</td></tr>}
        </tbody></table>
      </section>

      {pl && <>
        <section className="bloco">
          <div className="bloco-topo">
            <h3>v{pl.versao} · {pl.nome} <Selo tom={TOM[pl.status]}>{ROT[pl.status]}</Selo></h3>
            {eh('diretor', 'engenheiro') && pl.status === 'rascunho' && <button data-grava onClick={enviar}>Enviar para aprovação</button>}
            {eh('diretor') && pl.status === 'enviado' && <>
              <button data-grava onClick={() => acao('aprovar', 'Aprovar este planejamento? Depois de aprovado ele fica congelado e nunca mais pode ser alterado.')}>Aprovar e congelar</button>
              <button data-grava className="sec" onClick={() => acao('devolver')}>Devolver</button></>}
            {eh('diretor', 'engenheiro') && <button data-grava className="sec" onClick={duplicar}>Duplicar versão</button>}
            {edita && <button data-grava className="sec" onClick={distribuir}>Distribuir pelos meses</button>}
            {edita && <button data-grava className="link perigo" onClick={excluir}>Excluir rascunho</button>}
          </div>
          {pl.status === 'aprovado' && <p className="aviso">Este é o “Planejado” de {pl.ano}: o mínimo esperado pela empresa. Está congelado; as análises mensais comparam contra ele.</p>}
          <div className="abas passos-plano" role="navigation" aria-label="Passos do planejamento" style={{ marginBottom: 12, flexWrap: 'wrap' }}>{PASSOS.map(([n, l, tipo]) => <button key={n} type="button" onClick={() => irPasso(n, tipo)}>{n} · {l}</button>)}</div>
          <h4 style={{ margin: '0 0 6px' }} id="passo-1">Passo 1 · Dados da obra e parâmetros</h4>
          <div className="form">
            {[['nome', 'Nome da versão', 'text'], ['fator_dias', 'Fator de dias corridos (chuva e folgas)', 'number'], ['adm_central_pct', 'Taxa de adm. central (% do faturamento)', 'number'], ['imposto_pct', 'Impostos sobre o faturamento (%)', 'number'],
              ['mes_inicio', 'Mês de início do plano (1 a 12)', 'number'], ['lubrificante_pct', 'Lubrificante (% do diesel)', 'number'], ['leis_sociais_pct', 'Leis sociais (% sobre salário e HE)', 'number']].map(([k, l, t]) => (
              <label key={k}><span>{l}</span><input data-edita type={t} step="any" disabled={!edita} defaultValue={pl[k]} key={pl.id + k + pl[k]} onBlur={(e) => String(e.target.value) !== String(pl[k]) && param(k, e.target.value)} /></label>))}
          </div>
          <h4 style={{ margin: '14px 0 6px' }}>Parâmetros técnicos e preços do plano</h4>
          <div className="form">
            {PARAMS.map(([k, l, d]) => (<label key={k}><span>{l}</span><input data-edita type="number" step="any" disabled={!edita} defaultValue={pl.parametros?.[k] ?? ''} placeholder={String(d)} key={pl.id + k + (pl.parametros?.[k] ?? '')}
              onBlur={(e) => { const v = e.target.value; String(v) !== String(pl.parametros?.[k] ?? '') && tentar(async () => { await q(sb.from('planejamentos').update({ parametros: { ...(pl.parametros || {}), [k]: v === '' ? undefined : Number(v) } }).eq('id', pl.id)); if (k === 'preco_diesel') { const n = await sincDiesel(); if (n) avisar(`${n} linha(s) de diesel e lubrificante recalculada(s) pelo novo preço.`, 'ok') } }, recarregar) }} /></label>))}
          </div>
          <p className="nota">Valem como padrão nas fichas do apontador da obra (densidade, espessura, teor e tolerâncias) enquanto este for o planejamento aprovado do ano. Em branco, a ficha usa o valor mostrado em cinza. O teor por faixa vale sobre o teor geral quando a ficha da usina informa a faixa B ou C.
            Com o <b>preço do diesel</b> preenchido, cada equipamento com consumo em L/h gera sozinho as linhas de diesel e de lubrificante ({num(pl.lubrificante_pct)}% do diesel).</p>
          <div className="cartoes" style={{ marginTop: 12 }}>
            <div className="kpi"><span>Faturamento</span><b>{brl(res.fat)}</b></div><div className="kpi"><span>Custo</span><b>{brl(res.custo)}</b></div>
            <div className="kpi"><span>Rentabilidade</span><b className={res.resultado >= 0 ? 'pos' : 'neg'}>{brl(res.resultado)}</b><small> {pct(res.margem)}</small></div>
          </div>
        </section>

        <section className="bloco" id="passo-2">
          <div className="bloco-topo"><h3>Passo 2 · Plano de ataque e serviços</h3>{edita && <><button data-grava className="sec" onClick={puxarImposto}>Puxar alíquota de impostos</button><button data-grava className="sec" onClick={puxarFat}>Puxar faturamento do contrato</button></>}</div>
          {edita && <Crud table="plan_servicos" filter={{ plan_id: pl.id }} order="servico" podeEditar={edita} aoMudar={recarregar} key={pl.id + pl.status}
            acoes={(r) => <button className="link" onClick={() => setServSel(r.id)}>Recursos</button>} cols={[
              { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })), fmt: (v) => v },
              { k: 'unidade', label: 'Un', def: 'un', req: true }, { k: 'quantidade', label: 'Quantidade', type: 'number', def: 0 },
              { k: 'producao_dia', label: 'Produção por dia', type: 'number', def: 0 }, { k: 'faturamento', label: 'Faturamento', type: 'money', def: 0 },
              { k: 'mes_inicio', label: 'Mês de início (1 a 12)', type: 'number', dica: 'Em branco = mês de início do plano. Usado em “Distribuir pelos meses”.' }, { k: 'inicio', label: 'Data de início (cronograma)', type: 'date', hide: true, dica: 'Opcional: com a data, o cronograma mostra início e fim de cada serviço.' }, { k: 'ordem', label: 'Ordem de ataque', type: 'number', def: 0 },
            ]} />}
          <table><thead><tr><th>Serviço</th><th className="dir">Dias trabalhados</th><th className="dir">Dias corridos</th><th className="dir">Produção em 30 dias</th><th className="dir">Custo direto</th><th className="dir">Custo unitário</th><th className="dir">Faturamento</th><th className="dir">Resultado direto</th><th className="dir">%</th></tr></thead><tbody>
            {servs.map((s) => <tr key={s.id} className="clicavel" onClick={() => setServSel(s.id)}><td>{s.id === servSel ? '▸ ' : ''}{s.servico}</td><td className="dir">{num(s.dias_trab, 1)}</td><td className="dir">{num(s.dias_corridos, 0)}</td>
              <td className="dir">{num(s.producao_30d)} {s.unidade}</td><td className="dir">{brl(s.custo_total)}</td><td className="dir">{Number(s.quantidade) ? brl(s.custo_total / s.quantidade) + ' / ' + s.unidade : '—'}</td><td className="dir">{brl(s.faturamento)}</td>
              <td className={'dir ' + (s.faturamento - s.custo_total >= 0 ? 'pos' : 'neg')}>{Number(s.faturamento) ? brl(s.faturamento - s.custo_total) : '—'}</td><td className="dir">{Number(s.faturamento) ? pct((s.faturamento - s.custo_total) / s.faturamento * 100) : '—'}</td></tr>)}
            <tr className="total"><td colSpan="4">Total</td><td className="dir">{brl(soma(servs, (s) => s.custo_total))}</td><td /><td className="dir">{brl(res.fat)}</td><td className="dir">{brl(res.fat - soma(servs, (s) => s.custo_total))}</td><td className="dir">{res.fat ? pct((res.fat - soma(servs, (s) => s.custo_total)) / res.fat * 100) : '—'}</td></tr>
          </tbody></table>
        </section>

        {serv && <section className="bloco" id="passo-recursos">
          <div className="bloco-topo"><h3>Passos 3 a 8 · Recursos de {serv.servico}</h3><label className="linha">Serviço <select value={serv.id} onChange={(e) => setServSel(e.target.value)}>{servs.map((s) => <option key={s.id} value={s.id}>{s.servico}</option>)}</select></label></div>
          {edita && <div className="linha"><b>Gerar linhas com a regra de cálculo:</b><button data-grava className="sec" onClick={() => gerar('diesel')}>Diesel e lubrificante</button><button data-grava className="sec" onClick={() => gerar('he')}>Salário, horas extras e leis sociais</button><button data-grava className="sec" onClick={() => gerar('loc')}>Locação com garantia de horas</button><button data-grava className="sec" onClick={() => gerar('frete')}>Frete de material</button><button data-grava className="sec" onClick={() => gerar('mob')}>Mobilização e desmobilização</button></div>}
          <p className="nota">Cada recurso guarda o custo de <b>um dia</b> de serviço, de <b>uma unidade</b> produzida ou de <b>um mês</b> (indiretos). Custo-base = quantidade × coeficiente × preço.
            É esse detalhe que permite calcular o Projetado I e II no fechamento.</p>
          {(() => { const TR = { equipamento: ['3 · Equipamentos', 'dia', 'Nº de equipamentos', 'Horas por dia', 'Valor da hora (R$)', 'CC0033'], mao_de_obra: ['4 · Equipe', 'dia', 'Nº de pessoas', 'Dias pagos por dia trabalhado (1 = diária)', 'Custo por pessoa (R$)', servDireto ? 'CC0031' : 'CC0001'],
              material: ['5 · Materiais', 'unidade', 'Quantidade (1 = uma aplicação)', 'Consumo por unidade de serviço', 'Preço do material (R$)', 'CC0045'], terceiro: ['6 · Terceiros e fretes', 'unidade', 'Quantidade', 'Quantidade por unidade de serviço (ex.: t·km)', 'Preço unitário (R$)', 'CC0047'],
              outro: ['7 · Mobilização e outros', 'dia', 'Quantidade', 'Coeficiente', 'Preço unitário (R$)', ccs[0]?.codigo], indireto: ['8 · Indiretos', 'mes', 'Quantidade', 'Coeficiente', 'Custo mensal (R$)', 'CC0001'] }
            // puxar do cadastro: equipamento da obra (valor, forma de locação, garantia, consumo), função (salário de referência) e insumo (nome e centro de custo)
            const hDia = (e) => (Number(e.coef) > 1 ? Number(e.coef) : 8);   // o formulário novo nasce com 1; para equipamento, 8 h por dia const r4 = (v) => Math.round(v * 10000) / 10000
            const puxa = tipoRec === 'equipamento' && dados.eqs.length ? [{ k: '__cad', label: 'Puxar do cadastro de equipamentos', type: 'select', soTela: true, hide: true, options: dados.eqs.map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })),
                dica: 'Traz descrição, valor, forma de locação, garantia e consumo do cadastro. Valor por dia ou por mês entra convertido em valor da hora pelas horas por dia (e pelos dias trabalhados de um mês de 30 dias). Ajuste o que for diferente no plano.',
                aoEscolher: (v, ed) => { const e = dados.eqs.find((x) => x.id === v); if (!e) return {}; const u = e.valor_unidade, h = hDia(ed || {}), val = Number(e.valor) || 0
                  return { descricao: `${e.codigo} · ${e.descricao}`, base: 'dia', coef: h, ...(val > 0 && u !== 'km' ? { locacao: u, preco: u === 'hora' ? val : u === 'dia' ? r4(val / h) : r4(val / (h * 30 / (pl.fator_dias || 1))) } : {}),
                    ...(e.garantia_horas != null ? { garantia_h: e.garantia_horas } : {}), ...(e.medidor === 'horimetro' && Number(e.consumo_padrao) > 0 ? { consumo_lh: e.consumo_padrao } : {}) } } }]
              : tipoRec === 'mao_de_obra' && dados.funs.length ? [{ k: '__cad', label: 'Puxar do cadastro de funções', type: 'select', soTela: true, hide: true, options: dados.funs.map((f) => ({ v: f.id, l: f.nome + (Number(f.salario_ref) > 0 ? ` · ${brl(f.salario_ref)}` : '') })),
                dica: 'Traz o nome e o salário de referência como custo mensal por pessoa. Para gerar também horas extras e leis sociais, use o botão “Salário, horas extras e leis sociais”.',
                aoEscolher: (v) => { const f = dados.funs.find((x) => x.id === v); return f ? { descricao: `Salário · ${f.nome}`, base: 'mes', coef: 1, ...(Number(f.salario_ref) > 0 ? { preco: f.salario_ref } : {}) } : {} } }]
              : tipoRec === 'material' && dados.inss.length ? [{ k: '__cad', label: 'Puxar do cadastro de insumos', type: 'select', soTela: true, hide: true, options: dados.inss.map((i) => ({ v: i.id, l: `${i.descricao} (${i.unidade})` })),
                dica: 'Traz o nome e o centro de custo do insumo. O consumo por unidade de serviço e o preço são do plano.',
                aoEscolher: (v) => { const i = dados.inss.find((x) => x.id === v); return i ? { descricao: i.descricao, ...(i.cc && ccs.some((c) => c.codigo === i.cc) ? { cc: i.cc } : {}) } : {} } }] : []
            const doServ = recs.filter((r) => r.plan_servico_id === serv.id); const t = TR[tipoRec]
            return <>
              <div className="abas" style={{ marginBottom: 10 }}>{[['', 'Todos'], ...Object.entries(TR).map(([k, v]) => [k, v[0]])].map(([k, l]) => { const rs = k ? doServ.filter((r) => r.tipo === k) : doServ
                return <button key={k || 'todos'} className={tipoRec === k ? 'ativo' : ''} onClick={() => setTipoRec(k)}>{l}{rs.length ? ` · ${brl(soma(rs, (r) => r.custo_total))}` : ''}</button> })}</div>
              <Crud table="plan_recursos" titulo={(t ? t[0].replace(/^\d+ · /, '') : 'Recursos') + ' de ' + serv.servico} filter={tipoRec ? { plan_servico_id: serv.id, tipo: tipoRec } : { plan_servico_id: serv.id }} order="cc" podeEditar={edita} key={serv.id + pl.status + tipoRec + vRec}
                aoMudar={() => (edita ? tentar(sincDiesel, recarregar) : recarregar())}
                vazio={t ? `Nenhum recurso do tipo “${t[0].toLowerCase()}” neste serviço.` : 'Nenhum recurso neste serviço.'} cols={[
                ...puxa,
                ...(tipoRec ? [] : [{ k: 'tipo', label: 'Tipo', type: 'select', req: true, def: 'equipamento', options: Object.entries(TR).map(([v, x]) => ({ v, l: x[0].replace(/^\d+ · /, '') })) }]),
                { k: 'descricao', label: 'Recurso', req: true, fmt: (v, r) => { const x = recs.find((y) => y.id === r.id); return x?.auto ? <>{v} <Selo tom="azul">calculada pelo equipamento</Selo></> : v } },
                { k: 'cc', label: 'CC', type: 'select', req: true, def: t ? (ccs.some((c) => c.codigo === t[5]) ? t[5] : undefined) : undefined, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })), fmt: (v) => v },
                { k: 'base', label: 'Base', type: 'select', req: true, def: t ? t[1] : 'dia', options: [['dia', 'Por dia trabalhado'], ['unidade', 'Por unidade de serviço'], ['mes', 'Por mês']].map(([v, l]) => ({ v, l })) },
                { k: 'quantidade', label: t ? t[2] : 'Quantidade', type: 'number', def: 1, dica: t ? undefined : 'Nº de equipamentos / pessoas' },
                { k: 'coef', label: t ? t[3] : 'Coeficiente', type: 'number', def: 1, dica: t ? undefined : 'h/dia, L/dia ou taxa de consumo por unidade' },
                { k: 'preco', label: t ? t[4] : 'Preço unitário', type: 'money', def: 0 }, { k: 'meses', label: 'Meses (base mês)', type: 'number', def: 1, hide: !(t && t[1] === 'mes') },
                ...(tipoRec === 'equipamento' ? [{ k: 'locacao', label: 'Forma de locação', type: 'select', hide: true, options: [['hora', 'Por hora'], ['dia', 'Por dia'], ['mes', 'Por mês']].map(([v, l]) => ({ v, l })) }, { k: 'garantia_h', label: 'Garantia mínima (h/mês)', type: 'number', hide: true },
                  { k: 'consumo_lh', label: 'Consumo de diesel (L/h)', type: 'number', hide: true, dica: pl.parametros?.preco_diesel ? `Com o consumo informado, o sistema calcula os litros e cria sozinho as linhas de diesel (${brl(pl.parametros.preco_diesel)} por litro) e de lubrificante deste equipamento.` : 'Informe o preço do diesel nos parâmetros do plano (passo 1) para o sistema calcular sozinho o diesel e o lubrificante deste equipamento.' }] : []),
                ...(tipoRec === 'mao_de_obra' ? [{ k: 'he_dia', label: 'Horas extras previstas por pessoa por dia', type: 'number', hide: true, dica: 'Informativo: alimenta o quadro de horas extras previstas por mês.' }] : []),
                ...(serv.servico === 'C.INDIRETO' ? [{ k: 'setor', label: 'Setor', lista: SETORES, dica: 'Setor do custo indireto (administração, chefia, almoxarifado, topografia…).', fmt: (v) => v || '—' }] : []),
                { k: 'qtd_total', label: 'Quantidade total no plano', ro: true, fmt: (_v, r) => { const b = Number(r.quantidade) * Number(r.coef); const q = r.base === 'unidade' ? b * serv.quantidade : r.base === 'dia' ? b * serv.dias_trab : b * (Number(r.meses) || 1)
                  return q ? `${num(q)} ${r.base === 'unidade' ? '' : r.base === 'dia' ? (r.tipo === 'equipamento' ? 'h' : r.tipo === 'mao_de_obra' ? 'diárias' : '') : (r.tipo === 'mao_de_obra' ? 'pessoa·mês' : '')}`.trim() : '—' } },
                { k: 'custo', label: 'Custo total', ro: true, type: 'money', fmt: (_v, r) => brl(recs.find((x) => x.id === r.id)?.custo_total) },
              ]} /></> })()}
        </section>}

        <Anexos key={pl.id} tipo="planejamento" refId={pl.id} obraId={obra.id} titulo={`Anexos do planejamento v${pl.versao} (cubação, levantamentos, cotações)`} podeAnexar={eh('diretor', 'engenheiro', 'controller')} podeRemover={eh('diretor')} sugestao="Memória de cubação" />

        <Quadros servs={servs} recs={recs} distDe={distDe} ccs={ccs} fator={pl.fator_dias || 1} />
        <Cronograma pl={pl} servs={servs} />

        <section className="bloco" id="passo-9">
          <div className="bloco-topo"><h3>Passo 9 · Resumo de custos por serviço e CC</h3>
            <label className="linha">Comparar com <select value={comp} onChange={(e) => setComp(e.target.value)}><option value="">—</option>
              {dados.planos.filter((p) => p.id !== pl.id).map((p) => <option key={p.id} value={p.id}>v{p.versao} · {p.nome}</option>)}</select></label></div>
          <table><thead><tr><th>Serviço</th><th>Centro de custo</th><th className="dir">v{pl.versao}</th>{outro && <><th className="dir">v{outro.versao}</th><th className="dir">Diferença</th></>}</tr></thead><tbody>
            {[...new Set([...Object.keys(res.linhas), ...Object.keys(resOutro?.linhas || {})])].sort().map((k) => { const [s, c] = k.split('|'); const a = res.linhas[k] || 0, b = resOutro?.linhas[k] || 0
              return <tr key={k}><td>{s}</td><td>{c} · {ccs.find((x) => x.codigo === c)?.nome}</td><td className="dir">{brl(a)}</td>{outro && <><td className="dir">{brl(b)}</td><td className="dir">{brl(a - b)}</td></>}</tr> })}
            {[['Custo total', 'custo'], ['Faturamento', 'fat'], ['Rentabilidade', 'resultado']].map(([l, k]) => <tr key={k} className="total"><td colSpan="2">{l}</td><td className="dir">{brl(res[k])}</td>
              {outro && <><td className="dir">{brl(resOutro[k])}</td><td className="dir">{brl(res[k] - resOutro[k])}</td></>}</tr>)}
            <tr><td colSpan="2">Rentabilidade %</td><td className="dir">{pct(res.margem)}</td>{outro && <><td className="dir">{pct(resOutro.margem)}</td><td /></>}</tr>
          </tbody></table>
          {outro && <><h4>Custo por serviço: v{pl.versao} × v{outro.versao}</h4>
            <table><thead><tr><th>Serviço</th><th className="dir">Custo v{pl.versao}</th><th className="dir">Custo v{outro.versao}</th><th className="dir">Diferença</th><th className="dir">Rentabilidade v{pl.versao}</th><th className="dir">Rentabilidade v{outro.versao}</th><th className="dir">Diferença</th></tr></thead><tbody>
              {[...new Set([...Object.keys(res.linhas), ...Object.keys(resOutro.linhas)].map((k) => k.split('|')[0]))].sort().map((sv) => { const de = (r) => soma(Object.entries(r.linhas).filter(([k]) => k.split('|')[0] === sv), ([, v]) => v); const a = de(res), b = de(resOutro)
                const fa = Number(servs.find((x) => x.servico === sv)?.faturamento) || 0, fb = Number(dados.servs.find((x) => x.plan_id === outro.id && x.servico === sv)?.faturamento) || 0; const ra = fa - a, rb = fb - b
                return <tr key={sv}><td>{sv}</td><td className="dir">{brl(a)}</td><td className="dir">{brl(b)}</td><td className={'dir ' + (a - b > 0 ? 'neg' : a - b < 0 ? 'pos' : '')}>{brl(a - b)}</td>
                  <td className="dir">{fa ? `${brl(ra)} (${pct(ra / fa * 100)})` : '—'}</td><td className="dir">{fb ? `${brl(rb)} (${pct(rb / fb * 100)})` : '—'}</td><td className={'dir ' + (ra - rb < 0 ? 'neg' : ra - rb > 0 ? 'pos' : '')}>{fa || fb ? brl(ra - rb) : '—'}</td></tr> })}</tbody></table>
            <p className="nota">Rentabilidade do serviço = faturamento do serviço − custo (direto do serviço; adm. central e impostos aparecem em C.INDIRETO).</p>
            <CompDetalhe pl={pl} outro={outro} servs={servs} recs={recs} servsO={dados.servs.filter((x) => x.plan_id === outro.id)} recsO={dados.recs.filter((x) => x.plan_id === outro.id)} /></>}
        </section>

        <section className="bloco">
          <div className="bloco-topo"><h3>Passo 9 · Resumo de custos pelas linhas de centro de custo</h3></div>
          {(() => { const porCC = {}; for (const [k, v] of Object.entries(res.linhas)) { const c = k.split('|')[1]; porCC[c] = (porCC[c] || 0) + v }
            const lista = [...ccs].sort((a, b) => a.ordem - b.ordem); const tot = (t) => soma(lista.filter((c) => c.tipo === t), (c) => porCC[c.codigo] || 0); const ind = tot('indireto'), dir = tot('direto')
            return <><div className="rolagem" style={{ maxHeight: 520 }}><table><thead><tr><th>CC</th><th>Linha de custo</th><th>Grupo</th><th className="dir">Custo planejado</th><th className="dir">% do custo</th></tr></thead><tbody>
              {['indireto', 'direto'].flatMap((t) => [<tr key={t} className="nivel1"><td colSpan="3">Custo {t}</td><td className="dir">{brl(tot(t))}</td><td className="dir">{res.custo ? pct(tot(t) / res.custo * 100) : '—'}</td></tr>,
                ...lista.filter((c) => c.tipo === t).map((c) => <tr key={c.codigo}><td>{c.codigo}</td><td>{c.nome}</td><td>{c.gcc || '—'}</td><td className="dir">{porCC[c.codigo] ? brl(porCC[c.codigo]) : ''}</td><td className="dir">{porCC[c.codigo] && res.custo ? pct(porCC[c.codigo] / res.custo * 100) : ''}</td></tr>)])}
              <tr className="total"><td colSpan="3">Custo total</td><td className="dir">{brl(res.custo)}</td><td className="dir">100%</td></tr>
              <tr className="total"><td colSpan="3">Faturamento</td><td className="dir">{brl(res.fat)}</td><td /></tr>
              <tr className="total"><td colSpan="3">Rentabilidade</td><td className={'dir ' + (res.resultado >= 0 ? 'pos' : 'neg')}>{brl(res.resultado)}</td><td className="dir">{pct(res.margem)}</td></tr></tbody></table></div>
              <p className="nota">Percentual de indireto sobre o direto: <b>{dir ? pct(ind / dir * 100) : '—'}</b>. É esse percentual que se aplica igualmente sobre o custo direto de cada item para chegar ao custo unitário completo: custo unitário direto × (1 + {dir ? num(ind / dir * 100) : '0'}%).</p>
              <ItensCusto obra={obra} servs={servs} indPct={dir ? ind / dir * 100 : 0} planId={pl.id} recs={recs} /></> })()}
        </section>

        <section className="bloco" id="passo-11">
          <div className="bloco-topo"><h3>Passo 11 · Distribuição mensal (% do custo e % do faturamento)</h3>{edita && <button data-grava className="sec" onClick={distribuir}>Distribuir pelos meses</button>}</div>
          <div className="rolagem"><table>
            <thead><tr><th>Serviço</th><th />{MESES.map((m) => <th key={m} className="dir">{m}</th>)}<th className="dir">Soma</th></tr></thead>
            <tbody>
              {servs.flatMap((s) => ['pct_custo', 'pct_fat'].map((campo) => {
                const tot = MESES.reduce((a, _m, i) => a + Number(distDe(s.id, i + 1)[campo]), 0)
                return <tr key={s.id + campo}><td>{campo === 'pct_custo' ? s.servico : ''}</td><td>{campo === 'pct_custo' ? 'custo' : 'fat.'}</td>
                  {MESES.map((m, i) => <td key={m} className="dir">{edita
                    ? <input data-edita type="number" step="any" style={{ minWidth: 52 }} defaultValue={distDe(s.id, i + 1)[campo] || ''} key={s.id + campo + i + distDe(s.id, i + 1)[campo]} aria-label={`${s.servico} ${campo} ${m}`}
                      onBlur={(e) => Number(e.target.value || 0) !== Number(distDe(s.id, i + 1)[campo]) && gravarDist(s.id, i + 1, campo, e.target.value)} />
                    : (distDe(s.id, i + 1)[campo] ? num(distDe(s.id, i + 1)[campo]) : '')}</td>)}
                  <td className={'dir ' + (tot > 100.001 || (tot <= 0 && Number(campo === 'pct_custo' ? s.custo_total : s.faturamento) > 0) ? 'neg' : '')} title={tot <= 0 && Number(campo === 'pct_custo' ? s.custo_total : s.faturamento) > 0 ? 'Sem nenhum mês: este valor fica fora do fluxo mensal e da projeção' : undefined}>{num(tot)}%</td></tr>
              }))}
              {servs.filter((s) => MESES.some((_m, i) => Number(distDe(s.id, i + 1).qtd_fisica))).map((s) => <tr key={s.id + 'fis'}><td>{s.servico}</td><td>físico</td>{MESES.map((m, i) => <td key={m} className="dir">{Number(distDe(s.id, i + 1).qtd_fisica) ? num(distDe(s.id, i + 1).qtd_fisica) : ''}</td>)}<td className="dir">{num(MESES.reduce((a, _m, i) => a + Number(distDe(s.id, i + 1).qtd_fisica || 0), 0))} {s.unidade}</td></tr>)}
              <tr className="total"><td>Custo no mês</td><td />{mensal.map((m, i) => <td key={i} className="dir">{m.custo ? num(m.custo, 0) : ''}</td>)}<td className="dir">{num(soma(mensal, (m) => m.custo), 0)}</td></tr>
              <tr className="total"><td>Faturamento no mês</td><td />{mensal.map((m, i) => <td key={i} className="dir">{m.fat ? num(m.fat, 0) : ''}</td>)}<td className="dir">{num(soma(mensal, (m) => m.fat), 0)}</td></tr>
              <tr><td>Custo acumulado</td><td />{mensal.map((m, i) => { const ac = soma(mensal.slice(0, i + 1), (x) => x.custo); return <td key={i} className="dir nota">{ac ? num(ac, 0) : ''}</td> })}<td /></tr>
              <tr><td>Faturamento acumulado</td><td />{mensal.map((m, i) => { const ac = soma(mensal.slice(0, i + 1), (x) => x.fat); return <td key={i} className="dir nota">{ac ? num(ac, 0) : ''}</td> })}<td /></tr>
              <tr><td><b>Resultado no mês</b></td><td />{mensal.map((m, i) => <td key={i} className={'dir ' + (m.fat - m.custo < 0 ? 'neg' : 'pos')}>{m.fat || m.custo ? num(m.fat - m.custo, 0) : ''}</td>)}<td className="dir"><b>{num(soma(mensal, (m) => m.fat - m.custo), 0)}</b></td></tr>
              <tr><td><b>Resultado acumulado</b></td><td />{mensal.map((m, i) => { const ac = soma(mensal.slice(0, i + 1), (x) => x.fat - x.custo); return <td key={i} className={'dir ' + (ac < 0 ? 'neg' : 'pos')}>{mensal.slice(0, i + 1).some((x) => x.fat || x.custo) ? num(ac, 0) : ''}</td> })}<td /></tr>
            </tbody>
          </table></div>
        </section>
      </>}
    </>
  )
}

// quadro de pessoal e horas extras por mês, litros e horas de equipamento, e o indireto por setor e por centro de custo
function Quadros({ servs, recs, distDe, ccs, fator }) {
  const ativo = (sid, m) => Number(distDe(sid, m).pct_custo) > 0
  const mo = recs.filter((r) => r.tipo === 'mao_de_obra' && !/leis sociais|encargos|horas extras/i.test(r.descricao || '') && (r.base === 'mes' || r.base === 'dia'))
  const nomeFunc = (r) => String(r.descricao || '').replace(/^sal[aá]rio\s*·\s*/i, '')
  const funcs = [...new Set(mo.map(nomeFunc))].sort()
  const pessoas = (f, m) => soma(mo.filter((r) => nomeFunc(r) === f && ativo(r.plan_servico_id, m)), (r) => r.quantidade)
  const comHE = recs.filter((r) => r.tipo === 'mao_de_obra' && Number(r.he_dia) > 0)
  const heMes = (m) => soma(comHE.filter((r) => ativo(r.plan_servico_id, m)), (r) => { const s = servs.find((x) => x.id === r.plan_servico_id); const d = distDe(r.plan_servico_id, m); const dias = Number(d.dias_trab) || (s ? s.dias_trab * Number(d.pct_custo) / 100 : 0); return r.quantidade * r.he_dia * dias })
  const eqs = recs.filter((r) => r.tipo === 'equipamento' && r.base === 'dia')
  const ind = recs.filter((r) => servs.find((x) => x.id === r.plan_servico_id)?.servico === 'C.INDIRETO')
  const porSetor = {}; for (const r of ind) porSetor[r.setor || 'Sem setor'] = (porSetor[r.setor || 'Sem setor'] || 0) + Number(r.custo_30d)
  const porCC = {}; for (const r of ind) porCC[r.cc] = (porCC[r.cc] || 0) + Number(r.custo_30d)
  if (!funcs.length && !eqs.length && !ind.length) return null
  return (<section className="bloco"><div className="bloco-topo"><h3>Quadros do plano: pessoal, equipamentos e indireto</h3></div>
    {funcs.length > 0 && <><h4 style={{ margin: '6px 0' }}>Quadro de pessoal por função e mês</h4>
      <div className="rolagem"><table><thead><tr><th>Função</th>{MESES.map((m) => <th key={m} className="dir">{m}</th>)}</tr></thead>
        <tbody>{funcs.map((f) => <tr key={f}><td>{f}</td>{MESES.map((_, i) => <td key={i} className="dir">{pessoas(f, i + 1) ? num(pessoas(f, i + 1)) : ''}</td>)}</tr>)}
          <tr className="total"><td>Total de pessoas</td>{MESES.map((_, i) => <td key={i} className="dir">{soma(funcs, (f) => pessoas(f, i + 1)) ? num(soma(funcs, (f) => pessoas(f, i + 1))) : ''}</td>)}</tr>
          {comHE.length > 0 && <tr><td>Horas extras previstas</td>{MESES.map((_, i) => <td key={i} className="dir">{heMes(i + 1) ? num(heMes(i + 1), 0) + ' h' : ''}</td>)}</tr>}</tbody></table></div>
      {(() => { const todas = recs.filter((r) => r.tipo === 'mao_de_obra'); const grupo = (r) => (/leis sociais|encargos/i.test(r.descricao || '') ? 'Leis sociais' : /horas extras/i.test(r.descricao || '') ? 'Horas extras' : 'Salários')
        const val = (g, m) => soma(todas.filter((r) => grupo(r) === g), (r) => Number(r.custo_total) * Number(distDe(r.plan_servico_id, m).pct_custo) / 100)
        const G = ['Salários', 'Horas extras', 'Leis sociais']; const M12 = MESES.map((_, i) => i + 1); if (!MESES.some((_, i) => G.some((g) => val(g, i + 1)))) return null
        return <><h4 style={{ margin: '14px 0 6px' }}>Folha prevista por mês (R$)</h4>
          <div className="rolagem"><table><thead><tr><th>Parcela</th>{MESES.map((m) => <th key={m} className="dir">{m}</th>)}<th className="dir">Total</th></tr></thead>
            <tbody>{G.map((g) => <tr key={g}><td>{g}</td>{MESES.map((_, i) => <td key={i} className="dir">{val(g, i + 1) ? num(val(g, i + 1), 0) : ''}</td>)}<td className="dir">{num(soma(M12, (m) => val(g, m)), 0)}</td></tr>)}
              <tr className="total"><td>Custo de pessoal</td>{MESES.map((_, i) => <td key={i} className="dir">{soma(G, (g) => val(g, i + 1)) ? num(soma(G, (g) => val(g, i + 1)), 0) : ''}</td>)}<td className="dir">{num(soma(M12, (m) => soma(G, (g) => val(g, m))), 0)}</td></tr></tbody></table></div>
          <p className="nota">Custo das linhas de mão de obra de cada serviço, repartido pelos meses com o % de custo da distribuição mensal (passo 11). Salários, horas extras (50% + 1/6 de DSR) e leis sociais saem separados, como na previsão de folha da planilha.</p></> })()}
      <p className="nota">Conta as linhas de mão de obra (sem as de encargos e de horas extras) de cada serviço nos meses em que o serviço tem custo distribuído. As horas extras previstas vêm do campo “Horas extras previstas por pessoa por dia” das linhas de mão de obra.</p></>}
    {eqs.length > 0 && <><h4 style={{ margin: '14px 0 6px' }}>Equipamentos: horas, garantia e litros previstos</h4>
      <table><thead><tr><th>Serviço</th><th>Equipamento</th><th className="dir">Qtd</th><th className="dir">h/dia</th><th className="dir">Horas no plano</th><th className="dir">Horas por mês</th><th>Locação</th><th className="dir">Garantia (h/mês)</th><th className="dir">L/h</th><th className="dir">Litros no plano</th></tr></thead>
        <tbody>{eqs.map((r) => { const s = servs.find((x) => x.id === r.plan_servico_id); const h = r.quantidade * r.coef * (s?.dias_trab || 0); const hMes = r.coef * 30 / fator
          return <tr key={r.id}><td>{r.servico}</td><td>{r.descricao}</td><td className="dir">{num(r.quantidade)}</td><td className="dir">{num(r.coef)}</td><td className="dir">{num(h, 0)}</td><td className="dir">{num(hMes, 0)}</td><td>{r.locacao ? { hora: 'por hora', dia: 'por dia', mes: 'por mês' }[r.locacao] : '—'}</td>
            <td className="dir">{r.garantia_h != null ? <>{num(r.garantia_h)}{Number(r.garantia_h) > hMes && <> <Selo tom="alerta">acima das horas previstas</Selo></>}</> : '—'}</td><td className="dir">{r.consumo_lh != null ? num(r.consumo_lh) : '—'}</td><td className="dir">{r.consumo_lh != null ? num(h * r.consumo_lh, 0) : '—'}</td></tr> })}</tbody></table></>}
    {ind.length > 0 && <><h4 style={{ margin: '14px 0 6px' }}>Custo indireto mensal</h4>
      <div className="linha" style={{ alignItems: 'flex-start', gap: 24, flexWrap: 'wrap' }}>
        <table style={{ width: 'auto' }}><thead><tr><th>Setor</th><th className="dir">Custo em 30 dias</th></tr></thead><tbody>{Object.entries(porSetor).sort().map(([k, v]) => <tr key={k}><td>{k}</td><td className="dir">{brl(v)}</td></tr>)}<tr className="total"><td>Total</td><td className="dir">{brl(soma(Object.values(porSetor), (v) => v))}</td></tr></tbody></table>
        <table style={{ width: 'auto' }}><thead><tr><th>Centro de custo</th><th className="dir">Custo em 30 dias</th></tr></thead><tbody>{Object.entries(porCC).sort().map(([k, v]) => <tr key={k}><td>{k} · {ccs.find((c) => c.codigo === k)?.nome}</td><td className="dir">{brl(v)}</td></tr>)}<tr className="total"><td>Total</td><td className="dir">{brl(soma(Object.values(porCC), (v) => v))}</td></tr></tbody></table></div></>}
  </section>)
}

// custo unitário completo × preço de cada item do contrato (o custo do serviço é dividido entre os seus itens pelo valor do saldo)
// cronograma do plano: início de cada serviço e fim pela quantidade ÷ produção por dia, em dias corridos (fator de chuva e folgas)
function Cronograma({ pl, servs }) {
  const { dados } = useDados(() => sb.from('plan_servicos').select('id, inicio, mes_inicio').eq('plan_id', pl.id).then((r) => r.data || []), [pl.id, servs.length, soma(servs, (s) => Number(s.quantidade) + Number(s.producao_dia))])
  if (!dados) return null
  const iso = (d) => d.toISOString().slice(0, 10); const dia0 = new Date(pl.ano + '-01-01T12:00:00'), dias = (new Date(pl.ano + '-12-31T12:00:00') - dia0) / 864e5 + 1
  const ls = servs.filter((s) => Number(s.producao_dia) > 0 && Number(s.quantidade) > 0 && s.servico !== 'C.INDIRETO').map((s) => { const x = dados.find((d) => d.id === s.id) || {}
    const ini = new Date((x.inicio || `${pl.ano}-${String(x.mes_inicio || pl.mes_inicio || 1).padStart(2, '0')}-01`) + 'T12:00:00'); const uteis = Math.ceil(s.quantidade / s.producao_dia), corr = Math.max(1, Math.ceil(uteis * (pl.fator_dias || 1)))
    const fim = new Date(ini); fim.setDate(fim.getDate() + corr - 1); return { s, ini, fim, uteis, corr, comData: !!x.inicio } }).sort((a, b) => a.ini - b.ini)
  if (!ls.length) return null
  return (<><h4 style={{ marginTop: 18 }}>Cronograma dos serviços</h4>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Início</th><th>Fim previsto</th><th className="dir">Dias trabalhados</th><th className="dir">Dias corridos</th><th style={{ width: '38%' }}>{pl.ano}</th></tr></thead>
      <tbody>{ls.map(({ s, ini, fim, uteis, corr, comData }) => <tr key={s.id}><td>{s.servico}</td><td>{dataBR(iso(ini))}{!comData && <small className="nota"> · pelo mês de início</small>}</td><td>{dataBR(iso(fim))}{fim.getFullYear() > pl.ano && <> <Selo tom="alerta">passa do ano</Selo></>}</td><td className="dir">{uteis}</td><td className="dir">{corr}</td>
        <td><div style={{ position: 'relative', height: 12, background: 'var(--linha, #e5e0d5)', borderRadius: 3 }}><div style={{ position: 'absolute', left: `${Math.max(0, (ini - dia0) / 864e5 / dias * 100)}%`, width: `${Math.max(1, Math.min(100 - Math.max(0, (ini - dia0) / 864e5 / dias * 100), corr / dias * 100))}%`, top: 0, bottom: 0, background: 'var(--destaque, #f2a900)', borderRadius: 3 }} /></div></td></tr>)}</tbody></table></div>
    <p className="nota">Fim = início + (quantidade ÷ produção por dia) × fator de dias corridos. Informe a data de início de cada serviço no cadastro do serviço do plano; sem ela, vale o primeiro dia do mês de início.</p></>)
}

function ItensCusto({ obra, servs, indPct, planId, recs }) {
  const { dados, erro } = useDados(async () => { const [itens, precos] = await Promise.all([todos(() => sb.from('v_saldo_itens').select('*').eq('obra_id', obra.id).order('codigo').order('item_id')), sb.rpc('plan_precos_itens', { p_plan: planId }).then((r) => r.data || [])])
    return itens.map((i) => ({ ...i, preco: Number(precos.find((p) => p.item_id === i.item_id)?.preco ?? i.preco_unit) })) }, [obra.id, planId])   // preço reajustado e com deságio, como no faturamento do plano
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  // natureza de cada recurso do plano, para abrir o custo unitário do item
  const NAT = ['Mão de obra', 'Diesel', 'Lubrificante', 'Locação', 'Materiais', 'Terceiros', 'Outros']
  const nat = (r) => (r.tipo === 'mao_de_obra' ? 'Mão de obra' : /^diesel/i.test(r.descricao) || r.cc === 'CC0035' ? 'Diesel' : /^lubrificante/i.test(r.descricao) || r.cc === 'CC0037' ? 'Lubrificante' : r.tipo === 'equipamento' ? 'Locação' : r.tipo === 'material' ? 'Materiais' : r.tipo === 'terceiro' ? 'Terceiros' : 'Outros')
  const itens = dados.filter((i) => Number(i.saldo_a_medir) > 0 && servs.some((s) => s.servico === i.servico && s.servico !== 'C.INDIRETO'))
  const linhas = itens.map((i) => { const s = servs.find((x) => x.servico === i.servico); const irmaos = itens.filter((x) => x.servico === i.servico)
    const valor = i.saldo_a_medir * i.preco; const totServ = soma(irmaos, (x) => x.saldo_a_medir * x.preco)
    const direto = irmaos.length === 1 && Number(s.quantidade) ? Number(s.custo_total) / s.quantidade : totServ ? Number(s.custo_total) * valor / totServ / i.saldo_a_medir : 0; const completo = direto * (1 + indPct / 100)
    const rs = (recs || []).filter((r) => r.plan_servico_id === s.id); const totR = soma(rs, (r) => r.custo_total)
    const abre = NAT.map((k) => [k, totR ? direto * soma(rs.filter((r) => nat(r) === k), (r) => r.custo_total) / totR : 0]).filter(([, v]) => Math.abs(v) > 0.00005)
    return { i, direto, completo, abre, margem: i.preco - completo, varios: irmaos.length > 1 } })
  return (<><h4 style={{ marginTop: 18 }} id="passo-10">Passo 10 · Custo unitário × preço por item do contrato</h4>
    <div className="rolagem"><table><thead><tr><th>Item</th><th>Serviço</th><th>Un.</th><th className="dir">Saldo a medir</th><th className="dir">Custo unitário direto</th><th className="dir">Com indireto</th><th className="dir">Preço (reajustado, com deságio)</th><th className="dir">Margem por unidade</th><th className="dir">%</th><th className="dir">Faturamento do saldo</th><th className="dir">Custo do saldo</th><th className="dir">Resultado do item</th></tr></thead>
      <tbody>{linhas.map(({ i, direto, completo, margem, varios, abre }) => <tr key={i.item_id}><td style={{ minWidth: 300 }}>{i.codigo} · {i.descricao}{varios && <small className="nota"> · rateado</small>}
          {abre.length > 0 && <><br /><small className="nota">{abre.map(([k, v]) => `${k} ${brl(v)}`).join(' · ')} · Indireto {brl(completo - direto)}</small></>}</td><td>{i.servico}</td><td>{i.unidade}</td><td className="dir">{num(i.saldo_a_medir)}</td>
        <td className="dir">{brl(direto)}</td><td className="dir">{brl(completo)}</td><td className="dir">{brl(i.preco)}{Math.abs(i.preco - i.preco_unit) > 0.005 && <><br /><small className="nota">contrato {brl(i.preco_unit)}</small></>}</td><td className={'dir ' + (margem >= 0 ? 'pos' : 'neg')}><b>{brl(margem)}</b></td><td className="dir">{Number(i.preco) ? pct(margem / i.preco * 100) : '—'}</td>
        <td className="dir">{brl(i.saldo_a_medir * i.preco)}</td><td className="dir">{brl(i.saldo_a_medir * completo)}</td><td className={'dir ' + (margem >= 0 ? 'pos' : 'neg')}>{brl(i.saldo_a_medir * margem)}</td></tr>)}
        {linhas.length > 0 && <tr className="total"><td colSpan="9">Total dos itens</td><td className="dir">{brl(soma(linhas, (l) => l.i.saldo_a_medir * l.i.preco))}</td><td className="dir">{brl(soma(linhas, (l) => l.i.saldo_a_medir * l.completo))}</td><td className="dir">{brl(soma(linhas, (l) => l.i.saldo_a_medir * l.margem))}</td></tr>}
        {!linhas.length && <tr><td colSpan="12" className="vazio">Nenhum item do contrato com saldo a medir nos serviços deste planejamento.</td></tr>}</tbody></table></div>
    <p className="nota">Custo direto do item = custo do serviço no planejamento dividido pela quantidade planejada do serviço, aberto por natureza (mão de obra, diesel, lubrificante, locação, materiais, terceiros) na linha de baixo de cada item. Quando um serviço tem mais de um item do contrato, o custo do serviço é rateado entre eles pelo valor do saldo a medir (“rateado”), supondo que o planejamento cobre esse saldo. O preço é o mesmo do faturamento do plano: contrato reajustado pelo índice e com o deságio da obra. O indireto aplicado é o percentual acima, com tudo o que foi planejado em centros de custo indiretos.</p></>)
}

// comparação detalhada de duas versões: o que mudou em cada serviço (quantidade, produção, faturamento) e em cada recurso (incluído, removido, quantidade, preço)
function CompDetalhe({ pl, outro, servs, recs, servsO, recsO }) {
  const [soMud, setSoMud] = useState(true)
  const d = (a, b) => Math.abs(Number(a || 0) - Number(b || 0)) > 0.005
  const sv = [...new Set([...servs, ...servsO].map((x) => x.servico))].sort().map((k) => ({ k, a: servs.find((x) => x.servico === k), b: servsO.find((x) => x.servico === k) }))
  const ch = (r) => [r.servico, r.cc, (r.descricao || '').trim().toLowerCase()].join('|')
  const rs = [...new Set([...recs, ...recsO].map(ch))].sort().map((k) => { const a = recs.filter((r) => ch(r) === k), b = recsO.filter((r) => ch(r) === k); const x = a[0] || b[0]
    const q = (l) => soma(l, (r) => r.quantidade * r.coef), c = (l) => soma(l, (r) => r.custo_total), pr = (l) => (l[0] ? Number(l[0].preco) : null)
    const oque = !b.length ? `só na v${pl.versao}` : !a.length ? `só na v${outro.versao}` : [d(q(a), q(b)) && 'quantidade', d(pr(a), pr(b)) && 'preço', a[0].base !== b[0].base && 'base', d(soma(a, (r) => r.meses), soma(b, (r) => r.meses)) && 'meses'].filter(Boolean).join(', ') || (d(c(a), c(b)) ? 'produção do serviço' : '')
    return { k, x, qa: q(a), qb: q(b), pa: pr(a), pb: pr(b), ca: c(a), cb: c(b), oque } })
  const lista = soMud ? rs.filter((r) => r.oque) : rs
  const T = ({ a, b, f = (v) => num(v) }) => <><td className="dir">{a == null ? '—' : f(a)}</td><td className="dir">{b == null ? '—' : f(b)}</td></>
  return (<><h4>O que mudou nos serviços: v{pl.versao} × v{outro.versao}</h4>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th className="dir">Quantidade v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Produção/dia v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Faturamento v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Custo v{pl.versao}</th><th className="dir">v{outro.versao}</th></tr></thead>
      <tbody>{sv.map(({ k, a, b }) => <tr key={k} className={!a || !b || d(a.quantidade, b.quantidade) || d(a.producao_dia, b.producao_dia) || d(a.faturamento, b.faturamento) || d(a.custo_total, b.custo_total) ? 'acima' : ''}><td>{k}{!b && <> <Selo tom="azul">só na v{pl.versao}</Selo></>}{!a && <> <Selo tom="alerta">só na v{outro.versao}</Selo></>}</td>
        <T a={a?.quantidade} b={b?.quantidade} /><T a={a?.producao_dia} b={b?.producao_dia} /><T a={a?.faturamento} b={b?.faturamento} f={brl} /><T a={a?.custo_total} b={b?.custo_total} f={brl} /></tr>)}</tbody></table></div>
    <div className="linha" style={{ marginTop: 14 }}><h4 style={{ margin: 0 }}>O que mudou nos recursos</h4><label className="linha"><input type="checkbox" checked={soMud} onChange={(e) => setSoMud(e.target.checked)} aria-label="Mostrar só o que mudou" /> Só o que mudou ({rs.filter((r) => r.oque).length} de {rs.length})</label></div>
    <div className="rolagem" style={{ maxHeight: 520 }}><table><thead><tr><th>Serviço</th><th>CC</th><th>Recurso</th><th className="dir">Qtd × coef. v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Preço v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Custo v{pl.versao}</th><th className="dir">v{outro.versao}</th><th className="dir">Diferença</th><th>Mudou</th></tr></thead>
      <tbody>{lista.map((r) => <tr key={r.k}><td>{r.x.servico}</td><td>{r.x.cc}</td><td>{r.x.descricao}</td><T a={r.ca || r.qa ? r.qa : null} b={r.cb || r.qb ? r.qb : null} /><T a={r.pa} b={r.pb} f={brl} /><T a={r.ca} b={r.cb} f={brl} />
        <td className={'dir ' + (r.ca - r.cb > 0.005 ? 'neg' : r.ca - r.cb < -0.005 ? 'pos' : '')}>{brl(r.ca - r.cb)}</td><td>{r.oque ? <Selo tom={r.oque === `só na v${pl.versao}` ? 'azul' : r.oque === `só na v${outro.versao}` ? 'alerta' : ''}>{r.oque}</Selo> : ''}</td></tr>)}
        {!lista.length && <tr><td colSpan="11" className="vazio">Nenhum recurso mudou entre as duas versões.</td></tr>}
        {lista.length > 0 && <tr className="total"><td colSpan="7">Diferença de custo direto {soMud ? 'das linhas que mudaram' : ''}</td><td className="dir">{brl(soma(lista, (r) => r.ca))}</td><td className="dir">{brl(soma(lista, (r) => r.cb))}</td><td className="dir">{brl(soma(lista, (r) => r.ca - r.cb))}</td><td /></tr>}</tbody></table></div>
    <p className="nota">Os recursos são casados pelo serviço, centro de custo e descrição. Um recurso renomeado aparece como “só” numa versão e “só” na outra. “Produção do serviço” = o recurso é igual, mas o custo mudou porque a quantidade ou a produção diária do serviço mudou.</p></>)
}
