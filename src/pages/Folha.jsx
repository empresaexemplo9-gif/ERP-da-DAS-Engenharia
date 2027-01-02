import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Modal, Carregando, Selo, brl, num, mesBR, dataBR, hojeISO, soma, tentar, confirmar, perguntar, avisar } from '../lib/util'
import { useApp } from '../App'
import { todos, emLotes } from './Colaboradores'
import { baixarExcel } from '../lib/xlsx'
import { abasDe, abaValida } from '../lib/ferramentas'

// descontos lançados no período, um por linha (vale, pensão, adiantamento, DGP); a diferença para o total aparece como outros
function Descontos({ hol, comp, L }) {
  const { dados } = useDados(() => sb.from('ponto_extras').select('subtipo, valor').eq('colaborador_id', hol.colaborador_id).eq('competencia', comp).eq('tipo', 'desconto').then((r) => r.data || []), [hol.colaborador_id, comp])
  const g = {}; for (const x of dados || []) { const k = (x.subtipo || '').trim() || 'Outros descontos'; g[k] = (g[k] || 0) + Number(x.valor || 0) }
  const resto = Number(hol.v_desconto || 0) - Object.values(g).reduce((a, b) => a + b, 0)
  return <>{Object.entries(g).map(([k, v]) => <L key={k} r={k} v={v} neg />)}{Math.abs(resto) > 0.005 && <L r="Outros descontos" v={resto} neg />}</>
}

// painel do DP: a situação do pessoal de todas as obras na competência (o DP da sede fecha todas as obras)
const PONTO = { aberto: ['Ponto em digitação', 'alerta'], enviado: ['Ponto aguardando o engenheiro', 'alerta'], aprovado: ['Ponto aprovado: pronta para a folha', 'azul'], folha_fechada: ['Folha fechada', 'ok'] }
function PainelDP({ comp }) {
  const { eh } = useApp()
  const { dados } = useDados(() => (eh('dp', 'diretor') && comp ? sb.rpc('dp_painel', { p_comp: comp }).then((r) => r.data || []) : Promise.resolve([])), [comp])
  if (!dados || dados.length < 1) return null
  const pend = (n, txt) => (n > 0 ? <Selo tom="alerta">{n} {txt}</Selo> : null)
  return (<section className="bloco"><div className="bloco-topo"><h3>Todas as obras em {mesBR(comp)}</h3></div>
    <div className="rolagem"><table><thead><tr><th>Obra</th><th className="dir">Ativos</th><th>Ponto e folha</th><th>Pendências para o DP</th><th className="dir">Folha calculada</th></tr></thead>
      <tbody>{dados.map((o) => <tr key={o.obra_id}><td><b>{o.codigo}</b><br /><small className="nota">{o.nome}</small></td><td className="dir">{o.ativos}</td>
        <td><Selo tom={PONTO[o.ponto_status]?.[1]}>{PONTO[o.ponto_status]?.[0] || o.ponto_status}</Selo></td>
        <td>{pend(o.admissoes, 'admissão(ões) para conferir')} {pend(o.demissoes_pedidas, 'demissão(ões) pedida(s)')} {pend(o.transf_pedidas, 'transferência(s) pedida(s)')} {pend(o.dgp_aguardando, 'DGP para programar')} {pend(o.dgp_programados, 'DGP a pagar')}
          {!(o.admissoes + o.demissoes_pedidas + o.transf_pedidas + o.dgp_aguardando + o.dgp_programados) && <small className="nota">nada pendente</small>}</td>
        <td className="dir">{o.folha_itens ? <>{brl(o.folha_liquido)}<br /><small className="nota">{o.folha_itens} colaborador(es)</small></> : '—'}</td></tr>)}</tbody></table></div>
    <p className="nota">Para trabalhar numa obra, escolha-a no seletor de obra no alto da tela. O DP recebe aviso quando a obra aprova o ponto, envia uma admissão, pede demissão ou transferência e quando o engenheiro aprova um DGP.</p></section>)
}

export default function Folha() {
  const { obra, eh } = useApp()
  const [mes, setMes] = useState(null); const abas = abasDe('folha'); const [abaEsc, setAba] = useState('folha'); const aba = abaValida(abas, abaEsc); const [hol, setHol] = useState(null); const [ano, setAno] = useState(new Date().getFullYear())
  useEffect(() => { q(sb.rpc('ponto_competencia', { p_obra: obra.id, p_data: hojeISO() })).then((c) => setMes(String(c).slice(0, 7))).catch(() => setMes(hojeISO().slice(0, 7))) }, [obra.id])
  const comp = mes ? mes + '-01' : null
  const { dados, erro, recarregar } = useDados(async () => {
    if (!comp) return null
    const [itens, periodo, par, guias, ret] = await Promise.all([
      todos(() => sb.from('folha_itens').select('*').eq('obra_id', obra.id).eq('competencia', comp).order('colaborador_id')),
      q(sb.from('ponto_periodos').select('*').eq('obra_id', obra.id).eq('competencia', comp).maybeSingle()),
      q(sb.from('folha_parametros').select('*').eq('ano', Number(mes.slice(0, 4))).maybeSingle()),
      q(sb.rpc('folha_guias', { p_obra: obra.id })), sb.rpc('inss_retido_saldo', { p_obra: obra.id }).then((x) => x.data || []),
    ])
    // pelo colaborador de cada linha da folha, e não pela obra atual do cadastro: quem foi transferido depois continua com nome e chapa aqui
    const cols = await emLotes([...new Set(itens.map((i) => i.colaborador_id))], (l) => sb.from('colaboradores').select('id, nome, chapa, tipo, servico').in('id', l), 100)
    return { itens: itens.map((i) => ({ ...i, c: cols.find((c) => c.id === i.colaborador_id) || {} })).sort((a, b) => (a.c.nome || '').localeCompare(b.c.nome || '')), periodo, par, guias: guias.filter((g) => g.competencia === comp), ret: ret.find((x) => x.competencia === comp) }
  }, [obra.id, comp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const st = dados.periodo?.status || 'aberto'
  // o DP (ou o diretor) marca a data e a conta do pagamento da folha e das guias; a baixa segue com o financeiro
  const programar = () => tentar(async () => {
    const [tit, contas] = await Promise.all([q(sb.rpc('fin_titulos', { p_obra: obra.id })), q(sb.from('fin_contas').select('id, nome').order('nome'))])
    const meus = tit.filter((t) => ['folha', 'guia_folha'].includes(t.origem) && ['aberto', 'programado'].includes(t.situacao))
    if (!meus.length) return avisar('Não há título da folha em aberto nesta obra.')
    const r = await perguntar('Programar pagamento da folha', [
      { k: 'data', label: 'Pagar em', type: 'date', req: true }, { k: 'conta', label: 'Conta', req: true, options: contas.map((c) => ({ v: c.id, l: c.nome })) }], { ok: 'Programar', msg: meus.map((t) => `${t.descricao}: ${brl(t.valor)}${t.programado_para ? ' (já programado para ' + dataBR(t.programado_para) + ')' : ''}`).join(' · ') })
    if (!r) return
    await q(sb.rpc('fin_programar', { p_itens: meus.map((t) => ({ origem: t.origem, origem_id: t.origem_id })), p_data: r.data, p_conta: r.conta, p_forma: null }))
    avisar('Pagamento programado. O financeiro verá a programação no contas a pagar.', 'ok')
  })
  const T = (k) => soma(dados.itens, (i) => (k === 'adic' ? Number(i.v_insalubridade) + Number(i.v_periculosidade) : i[k]))
  const calcular = () => tentar(async () => { await q(sb.rpc('folha_calcular', { p_obra: obra.id, p_comp: comp })) }, recarregar, 'Folha calculada.')
  const fechar = async () => (await confirmar(`A folha de ${mesBR(comp)} será fechada: o ponto do período fica bloqueado e o custo de pessoal (${brl(T('custo_total'))}) é lançado na obra por serviço e centro de custo.`, { titulo: 'Fechar a folha', ok: 'Fechar folha' })) &&
    tentar(() => q(sb.rpc('folha_fechar', { p_obra: obra.id, p_comp: comp })), recarregar, 'Folha fechada e custo de pessoal gerado.')
  const porRubrica = () => tentar(async () => { const rs = await todos(() => sb.rpc('folha_por_rubrica', { p_obra: obra.id, p_comp: comp }).order('nome').order('colaborador_id').order('codigo').order('chave'))
    baixarExcel(`folha_por_rubrica_${obra.codigo}_${mes}`, ['Chapa', 'Colaborador', 'Código', 'Rubrica', 'Tipo', 'Natureza eSocial', 'Referência', 'Valor'], rs.map((x) => [x.chapa, x.nome, x.codigo, x.descricao, x.tipo === 'provento' ? 'Provento' : 'Desconto', x.nat_esocial || '', x.referencia == null ? '' : Number(x.referencia), Number(x.valor)])) })
  // rascunho do evento de remuneração (S-1200) para conferência com o sistema de folha que transmite ao eSocial; não é transmitido daqui
  const esocial = () => tentar(async () => { const [rs, emp] = await Promise.all([todos(() => sb.rpc('folha_por_rubrica', { p_obra: obra.id, p_comp: comp }).order('nome').order('colaborador_id').order('codigo').order('chave')), q(sb.from('empresa').select('cnpj').limit(1))])
    const x = (v) => String(v ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); const dig = (v) => String(v || '').replace(/\D/g, '')
    const cols = [...new Set(rs.map((r) => r.colaborador_id))].map((id) => rs.filter((r) => r.colaborador_id === id))
    const sem = cols.filter((c) => dig(c[0].cpf).length !== 11).map((c) => c[0].nome); if (sem.length) throw new Error('Colaborador(es) sem CPF válido: ' + sem.join(', '))
    const xml = '<?xml version="1.0" encoding="UTF-8"?>\n<!-- RASCUNHO para conferência: gerado pelo EAR, não transmitido. O envio ao eSocial é feito pelo sistema de folha homologado. -->\n<eSocial>\n' + cols.map((c) =>
      `  <evtRemun>\n    <ideEvento><indRetif>1</indRetif><perApur>${mes}</perApur></ideEvento>\n    <ideEmpregador><tpInsc>1</tpInsc><nrInsc>${dig(emp[0]?.cnpj).slice(0, 8)}</nrInsc></ideEmpregador>\n    <ideTrabalhador><cpfTrab>${dig(c[0].cpf)}</cpfTrab></ideTrabalhador>\n    <dmDev><ideDmDev>${x(obra.codigo)}-${mes}</ideDmDev><codCateg>101</codCateg>\n      <infoPerApur><ideEstabLot><remunPerApur><matricula>${x(c[0].chapa)}</matricula>\n` +
      c.map((r) => `        <itensRemun><codRubr>${x(r.codigo)}</codRubr><ideTabRubr>EAR</ideTabRubr>${r.referencia != null && Number(r.referencia) ? `<qtdRubr>${Number(r.referencia).toFixed(2)}</qtdRubr>` : ''}<vrRubr>${Number(r.valor).toFixed(2)}</vrRubr></itensRemun>`).join('\n') +
      '\n      </remunPerApur></ideEstabLot></infoPerApur>\n    </dmDev>\n  </evtRemun>').join('\n') + '\n</eSocial>\n'
    const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([xml], { type: 'application/xml' })); a.download = `esocial_S1200_rascunho_${obra.codigo}_${mes}.xml`; document.body.appendChild(a); a.click(); a.remove() }, null, 'Arquivo de conferência gerado. Ele não é transmitido ao eSocial por aqui.')
  const exemplo = dados.itens.some((i) => i.exemplo) || dados.par?.exemplo
  const L = ({ r, v, neg }) => (Number(v) ? <tr><td>{r}</td><td className={'dir ' + (neg ? 'neg' : '')}>{neg ? '−' : ''}{brl(v)}</td></tr> : null)

  return (
    <>
      <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {aba === 'folha' && <>
        <PainelDP comp={comp} />
        <section className="bloco">
          <div className="bloco-topo"><h3>Folha de {mesBR(comp)} · {obra.codigo} {st === 'folha_fechada' ? <Selo tom="ok">Fechada por {dados.periodo.fechado_por}</Selo> : st === 'aprovado' ? <Selo tom="azul">Ponto aprovado</Selo> : <Selo tom="alerta">Ponto ainda não aprovado</Selo>}</h3>
            <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês da folha" />
            {st === 'aprovado' && <button data-grava className={dados.itens.length ? 'sec' : ''} onClick={calcular}>{dados.itens.length ? 'Recalcular' : 'Calcular folha'}</button>}
            {st === 'aprovado' && dados.itens.length > 0 && <button data-grava onClick={fechar}>Fechar folha → custo</button>}
            {dados.itens.length > 0 && <><button className="sec" onClick={porRubrica}>Folha por rubrica (Excel)</button><button className="sec" onClick={esocial}>Remuneração para o eSocial (rascunho)</button></>}
            <button className="sec" onClick={() => window.print()}>Imprimir</button></div>
          {st === 'folha_fechada' && <p><button data-grava className="sec" onClick={programar}>Programar pagamento dos salários e guias</button></p>}
          {st !== 'aprovado' && st !== 'folha_fechada' && <p className="aviso">A folha só é calculada depois que o ADM envia o ponto e o engenheiro aprova (tela “Ponto diário”).</p>}
          {exemplo && <p className="erro"><b>Tabelas de exemplo.</b> Os valores de INSS, IRRF e encargos deste ano ainda são de referência (2024) e não foram conferidos pelo DP. A folha pode ser calculada para conferência, mas não pode ser fechada nem usada para pagamento. Ajuste em “Tabelas e encargos” e desmarque “exemplo”.</p>}
          <div className="cartoes">
            <div className="kpi"><span>Colaboradores</span><b>{dados.itens.length}</b></div><div className="kpi"><span>Bruto</span><b>{brl(T('bruto'))}</b></div>
            <div className="kpi"><span>Líquido a pagar</span><b>{brl(T('liquido'))}</b></div><div className="kpi"><span>Encargos e provisões</span><b>{brl(T('encargos'))}</b></div>
            <div className="kpi destaque"><span>Custo de pessoal da obra</span><b>{brl(T('custo_total'))}</b></div>
          </div>
        </section>
        <section className="bloco"><div className="bloco-topo"><h3>Por colaborador</h3></div>
          <div className="rolagem"><table>
            <thead><tr><th>Chapa</th><th>Colaborador</th><th className="dir">Dias</th><th className="dir">Salário</th><th className="dir">Insal. / peric.</th><th className="dir">HE 50%</th><th className="dir">HE 100%</th><th className="dir">Ad. noturno</th><th className="dir">DSR</th><th className="dir">Gratif.</th><th className="dir">Reemb.</th>
              <th className="dir">Bruto</th><th className="dir">INSS</th><th className="dir">IRRF</th><th className="dir">Descontos</th><th className="dir">Líquido</th><th className="dir">Encargos</th><th className="dir">Custo</th></tr></thead>
            <tbody>{dados.itens.map((i) => <tr key={i.colaborador_id} className="clicavel" onClick={() => setHol(i)}><td>{i.c.chapa}</td><td>{i.c.nome}</td><td className="dir">{num(i.dias_pagos)}{(i.faltas > 0 || i.dsr_perdidos > 0) && <><br /><small className="nota">{i.faltas} falta(s){i.dsr_perdidos > 0 ? ` + ${i.dsr_perdidos} DSR` : ''}</small></>}</td><td className="dir">{brl(i.v_salario)}</td><td className="dir">{brl(Number(i.v_insalubridade) + Number(i.v_periculosidade))}{Number(i.v_insalubridade) > 0 && <><br /><small className="nota">insalubridade</small></>}{Number(i.v_periculosidade) > 0 && <><br /><small className="nota">periculosidade</small></>}</td>
              <td className="dir">{brl(i.v_he50)}<br /><small className="nota">{num(i.he50_h)} h</small></td><td className="dir">{brl(i.v_he100)}<br /><small className="nota">{num(i.he100_h)} h</small></td><td className="dir">{brl(i.v_noturno)}{Number(i.noturno_h) > 0 && <><br /><small className="nota">{num(i.noturno_h)} h</small></>}</td><td className="dir">{brl(i.v_dsr)}</td>
              <td className="dir">{brl(i.v_gratificacao)}</td><td className="dir">{brl(i.v_reembolso)}</td><td className="dir"><b>{brl(i.bruto)}</b></td><td className="dir">{brl(i.inss)}</td><td className="dir">{brl(i.irrf)}</td><td className="dir">{brl(i.v_desconto)}</td>
              <td className="dir"><b>{brl(i.liquido)}</b></td><td className="dir">{brl(i.encargos)}</td><td className="dir">{brl(i.custo_total)}</td></tr>)}
              {!dados.itens.length && <tr><td colSpan="18" className="vazio">Folha ainda não calculada para este mês.</td></tr>}
              {dados.itens.length > 0 && <tr className="total"><td colSpan="3">Total</td>{['v_salario', 'adic', 'v_he50', 'v_he100', 'v_noturno', 'v_dsr', 'v_gratificacao', 'v_reembolso', 'bruto', 'inss', 'irrf', 'v_desconto', 'liquido', 'encargos', 'custo_total'].map((k) => <td key={k} className="dir">{brl(T(k))}</td>)}</tr>}</tbody>
          </table></div>
          <p className="nota">Clique num colaborador para ver o holerite. Mês comercial de 30 dias; cada falta sem justificativa tira o dia e o descanso remunerado da semana (domingo e feriado), salvo se a obra estiver configurada para não descontar; hora = (salário + adicional de insalubridade ou periculosidade) ÷ 220; DSR = (horas extras + adicional noturno) ÷ dias úteis × domingos e feriados do período. Adicional noturno = horas noturnas do ponto × hora normal × percentual da obra, com a hora reduzida quando configurada.</p></section>
        <section className="bloco"><div className="bloco-topo"><h3>Guias de {mesBR(comp)}</h3></div>
          <div className="rolagem"><table>
            <thead><tr><th>Guia</th><th>Documento</th><th>Favorecido</th><th>Vencimento</th><th className="dir">Valor</th></tr></thead>
            <tbody>{dados.guias.map((g) => <tr key={g.tributo + g.descricao}><td>{g.descricao}</td><td>{g.documento}</td><td>{g.favorecido}</td><td>{dataBR(g.vencimento)}</td><td className="dir"><b>{brl(g.valor)}</b></td></tr>)}
              {!dados.guias.length && <tr><td colSpan="5" className="vazio">{st === 'folha_fechada' ? 'Nenhum valor a recolher neste mês.' : 'As guias aparecem quando a folha do mês é fechada.'}</td></tr>}
              {dados.guias.length > 0 && <tr className="total"><td colSpan="4">Total a recolher</td><td className="dir">{brl(soma(dados.guias, (g) => g.valor))}</td></tr>}</tbody>
          </table></div>
          {dados.ret && <p className="aviso">INSS retido pelo cliente nas notas emitidas neste mês: {brl(dados.ret.retido)}. Compensado na guia: {brl(dados.ret.compensado)}.{Number(dados.ret.sobra) > 0 ? ` Sobra de ${brl(dados.ret.sobra)} que não coube na guia: fica como crédito a compensar nos meses seguintes ou a pedir restituição (o sistema não transporta o crédito sozinho).` : ''}</p>}
          <p className="nota">Ao fechar a folha, as guias entram sozinhas em contas a pagar (tela “Financeiro”), com vencimento no dia 20 do mês seguinte, antecipado quando cai em fim de semana. INSS = retido dos colaboradores + parte da empresa, RAT e terceiros; os recibos aprovados de férias, 13º e rescisão do mês entram com o INSS retido, a parte da empresa e o FGTS (o FGTS de cada rescisão vai em guia rescisória própria, com a multa sobre o saldo, vencendo 10 dias depois do desligamento). O INSS da 2ª parcela do 13º sai em guia separada, com vencimento em 20 de dezembro. O valor serve para programar o pagamento: a guia oficial é a emitida pela DCTFWeb e pelo FGTS Digital, e a diferença, se houver, deve ser conferida com a contabilidade.</p></section>
      </>}
      {aba === 'rub' && <><p className="aviso">Cada verba que o sistema calcula tem aqui o código, a descrição, a natureza do eSocial e as incidências. Os códigos e naturezas iniciais são de referência: confira com a tabela de rubricas do sistema de folha da empresa e desmarque “exemplo”. As incidências valem no cálculo: a base de INSS, de IRRF e de FGTS soma só as verbas marcadas; o DSR é calculado sobre as verbas com incidência de DSR; a média para 13º, férias e rescisão usa as verbas com reflexo. Alterar uma incidência muda as próximas folhas calculadas: confira com a contabilidade antes.</p>
        <Crud table="folha_rubricas" pk="chave" titulo="Rubricas da folha" order="codigo" podeCriar={false} podeExcluir={false} podeEditar={eh('diretor', 'dp')} cols={[
          { k: 'codigo', label: 'Código', req: true }, { k: 'descricao', label: 'Rubrica', req: true }, { k: 'tipo', label: 'Tipo', ro: true, fmt: (v) => (v === 'provento' ? 'Provento' : 'Desconto') },
          { k: 'nat_esocial', label: 'Natureza eSocial' }, { k: 'inc_inss', label: 'Incide INSS', type: 'bool' }, { k: 'inc_irrf', label: 'Incide IRRF', type: 'bool' }, { k: 'inc_fgts', label: 'Incide FGTS', type: 'bool' }, { k: 'inc_dsr', label: 'Gera DSR', type: 'bool' }, { k: 'inc_13', label: 'Reflexo no 13º', type: 'bool' }, { k: 'inc_ferias', label: 'Reflexo nas férias', type: 'bool' },
          { k: 'exemplo', label: 'Exemplo (não conferida)', type: 'bool' }]} /></>}
      {aba === 'tab' && <>
        <label className="linha">Ano <input type="number" value={ano} onChange={(e) => setAno(Number(e.target.value))} style={{ width: 100 }} /></label>
        <p className="aviso">Tabelas cadastráveis, atualizadas todo ano pelo DP com orientação da contabilidade. Enquanto “exemplo” estiver marcado, a folha do ano não pode ser fechada.</p>
        <Crud table="folha_parametros" pk="ano" titulo="Encargos da empresa e parâmetros" order="ano" podeExcluir={false} aoMudar={recarregar} cols={[
          { k: 'ano', label: 'Ano', type: 'number', req: true, fmt: (v) => v }, { k: 'inss_patronal_pct', label: 'INSS patronal (%)', type: 'number', def: 20 }, { k: 'rat_pct', label: 'RAT × FAP (%)', type: 'number', def: 3 },
          { k: 'terceiros_pct', label: 'Terceiros (%)', type: 'number', def: 5.8 }, { k: 'fgts_pct', label: 'FGTS (%)', type: 'number', def: 8 }, { k: 'prov_ferias_pct', label: 'Provisão de férias (%)', type: 'number', def: 11.11 },
          { k: 'prov_13_pct', label: 'Provisão de 13º (%)', type: 'number', def: 8.33 }, { k: 'deducao_dependente', label: 'Dedução por dependente no IRRF (R$)', type: 'money', def: 0 },
          { k: 'salario_minimo', label: 'Salário mínimo (R$)', type: 'money', def: 0, dica: 'Base do adicional de insalubridade.' },
          { k: 'insalubridade_base', label: 'Base da insalubridade', type: 'select', def: 'minimo', options: [{ v: 'minimo', l: 'Salário mínimo' }, { v: 'salario', l: 'Salário do colaborador' }], dica: 'Use o salário do colaborador só se a convenção coletiva determinar.' },
          { k: 'periculosidade_pct', label: 'Periculosidade (%)', type: 'number', def: 30 },
          { k: 'exemplo', label: 'Valores de exemplo (não conferidos)', type: 'bool', def: true }]} />
        {['inss', 'irrf'].map((t) => <Crud key={t + ano} table="folha_faixas" titulo={(t === 'inss' ? 'Tabela do INSS (progressiva por faixa) de ' : 'Tabela do IRRF de ') + ano} filter={{ ano, tipo: t }} order="ate" cols={[
          { k: 'ate', label: 'Até (R$)', type: 'money', dica: t === 'inss' ? 'A última faixa é o teto.' : 'Em branco = acima da última faixa.', fmt: (v) => (v == null ? 'Acima' : brl(v)) },
          { k: 'aliquota', label: 'Alíquota (%)', type: 'number', req: true }, ...(t === 'irrf' ? [{ k: 'deduzir', label: 'Parcela a deduzir (R$)', type: 'money', def: 0 }] : [])]} />)}
      </>}
      {hol && <Modal titulo={`Holerite · ${hol.c.chapa} · ${hol.c.nome}`} onClose={() => setHol(null)}>
        <p className="nota">{obra.codigo} · folha de {mesBR(comp)} · salário-base {brl(hol.salario_base)} · {num(hol.dias_pagos)} dias pagos{hol.faltas ? ` · ${hol.faltas} falta(s)` : ''}{hol.dsr_perdidos ? ` · ${hol.dsr_perdidos} descanso(s) semanal(is) perdido(s) por falta` : ''}</p>
        {hol.exemplo && <p className="erro">Calculado com tabelas de exemplo: não usar para pagamento.</p>}
        <table><thead><tr><th>Proventos</th><th className="dir">Valor</th></tr></thead><tbody>
          <L r="Salário" v={hol.v_salario} /><L r="Adicional de insalubridade" v={hol.v_insalubridade} /><L r="Adicional de periculosidade" v={hol.v_periculosidade} /><L r={`Horas extras a 50% (${num(hol.he50_h)} h)`} v={hol.v_he50} /><L r={`Horas extras a 100% (${num(hol.he100_h)} h)`} v={hol.v_he100} />
          <L r={`Adicional noturno (${num(hol.noturno_h)} h)`} v={hol.v_noturno} /><L r="DSR sobre horas extras e adicional noturno" v={hol.v_dsr} /><L r="Gratificações e prêmios" v={Number(hol.v_gratificacao) - Number(hol.v_premiacao || 0)} /><L r="Premiação (horas acima do limite)" v={hol.v_premiacao} /><L r="Reembolso de passagem e alimentação" v={hol.v_reembolso} />
          <tr className="total"><td>Total de proventos</td><td className="dir">{brl(hol.bruto)}</td></tr></tbody></table>
        <table><thead><tr><th>Descontos</th><th className="dir">Valor</th></tr></thead><tbody>
          <L r="INSS" v={hol.inss} neg /><L r="IRRF" v={hol.irrf} neg /><Descontos hol={hol} comp={comp} L={L} />
          <tr className="total"><td>Líquido a receber</td><td className="dir">{brl(hol.liquido)}</td></tr></tbody></table>
        {hol.dsr_perdidos > 0 && <p className="aviso">Falta sem justificativa na semana: além do(s) {hol.faltas} dia(s) de falta, {hol.dsr_perdidos} dia(s) de descanso remunerado (domingo ou feriado da mesma semana) deixaram de ser pagos (Lei 605/49, art. 6º). Desconto de {brl(hol.salario_base / 30 * hol.dsr_perdidos)} no salário.</p>}
        {Number(hol.acima_h) > 0 && <p className="aviso">{num(hol.acima_h)} h acima do limite diário neste período, {Number(hol.acima_banco_h) > 0 ? 'levadas ao banco de horas (não pagas nesta folha)' : Number(hol.v_premiacao) > 0 ? 'pagas como premiação' : Number(hol.v_acima_premio) > 0 ? 'pagas como gratificação' : 'pagas como hora extra'}.</p>}
        <p className="nota">FGTS do mês: {brl(hol.fgts)} · Encargos e provisões da empresa: {brl(hol.encargos)} · Custo total para a obra: {brl(hol.custo_total)}</p>
        <div className="form-acoes"><button className="sec" onClick={() => window.print()}>Imprimir</button></div>
      </Modal>}
    </>
  )
}
