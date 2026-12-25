import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, brl, num, dataBR, mesBR, hojeISO, soma, tentar, confirmar } from '../lib/util'
import { TIPOS_CLIENTE } from './Cadastros'
import { useApp } from '../App'

const vig = [{ k: 'vigencia_ini', label: 'Vigência a partir de', type: 'date', req: true, def: () => '2000-01-01' }, { k: 'vigencia_fim', label: 'Vigência até', type: 'date', dica: 'Em branco = sem data de fim.' }]
const pc = (v) => num(v, 4) + '%'

export default function Impostos() {
  const { obra, regra } = useApp()
  const [aba, setAba] = useState('apur'); const [n, setN] = useState(0)
  const [mes, setMes] = useState(() => { const d = new Date(); d.setDate(0); return d.toISOString().slice(0, 7) })
  const comp = mes + '-01'
  const { dados, erro, recarregar } = useDados(async () => {
    const [apur, pct, pctHoje, muns, guias] = await Promise.all([
      q(sb.rpc('imp_apuracao', { p_obra: obra.id, p_comp: comp })), q(sb.rpc('imposto_pct', { p_obra: obra.id, p_data: comp })), q(sb.rpc('imposto_pct', { p_obra: obra.id, p_data: hojeISO() })),
      q(sb.from('imp_municipios').select('id, participacao_pct, vigencia_ini, vigencia_fim').eq('obra_id', obra.id)), q(sb.from('fin_avulsos').select('documento').eq('cancelado', false).like('documento', `IMP:${obra.id}:${comp}:%`)),
    ])
    return { apur, pct: Number(pct), pctHoje: Number(pctHoje), muns, guias: guias.map((g) => g.documento) }
  }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const ativo = dados.muns.length > 0
  const fx = regra ? regra('imposto_pct_obra', null) : null; const pctFixo = typeof fx === 'number' ? fx : null   // alíquota total própria da obra, em Regras da empresa
  const vigentes = dados.muns.filter((m) => m.vigencia_ini <= comp && (!m.vigencia_fim || m.vigencia_fim >= comp))
  const part = soma(vigentes, (m) => m.participacao_pct)
  const aGerar = dados.apur.filter((a) => Number(a.a_recolher) > 0 && !dados.guias.includes(a.chave))
  const gerar = async () => (await confirmar(`Serão criadas ${aGerar.length} guia(s) em contas a pagar, no total de ${brl(soma(aGerar, (a) => a.a_recolher))}. As guias não geram custo de novo: o imposto já está no RD.`, { titulo: 'Gerar guias de ' + mesBR(comp), ok: 'Gerar guias' })) &&
    tentar(() => q(sb.rpc('imp_gerar_guias', { p_obra: obra.id, p_comp: comp })), recarregar, 'Guias lançadas em contas a pagar.')
  const mudou = () => { setN(n + 1) }

  return (
    <>
      <div className="abas">{[['apur', 'Apuração do mês'], ['mun', 'ISS por município'], ['fed', 'Tributos federais'], ['ret', 'Retenções na NF'], ['adm', 'Administração central']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      <p className="aviso">As alíquotas e as regras de base de cálculo devem ser validadas com a contabilidade. Os tributos federais vêm com a referência gerencial informada pelo diretor (6,73% em obras e 14,53% em projetos); a reforma tributária (CBS e IBS) entra por vigência, sem alterar os meses anteriores.</p>
      {pctFixo != null && <p className="aviso"><b>{obra.codigo} usa a alíquota total própria de {pc(pctFixo)}</b>, definida em “Regras da empresa”. O RD, o planejamento, a projeção e o contábil usam esse percentual, e não a soma de ISS e federais calculada aqui. A apuração por tributo abaixo continua servindo para gerar as guias.</p>}
      {!ativo && pctFixo == null && !obra.vazia && <p className="erro"><b>{obra.codigo} ainda usa o percentual do planejamento.</b> A obra passa a usar este módulo quando tiver ao menos um município configurado em “ISS por município”. A partir daí o RD, a projeção e o contábil usam a alíquota calculada aqui.</p>}

      {aba === 'apur' && <section className="bloco">
        <div className="bloco-topo"><h3>Apuração de {mesBR(comp)} · {obra.codigo}</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês" />
          {aGerar.length > 0 && <button onClick={gerar}>Gerar {aGerar.length} guia(s) em contas a pagar</button>}</div>
        <div className="cartoes">
          <div className="kpi"><span>Alíquota efetiva no mês</span><b>{pc(dados.pct)}</b><small>{pctFixo != null ? 'alíquota própria da obra (Regras da empresa)' : ativo ? 'ISS + federais, pelo módulo' : 'percentual do planejamento'}</small></div>
          <div className="kpi"><span>Imposto devido</span><b>{brl(soma(dados.apur, (a) => a.devido))}</b></div>
          <div className="kpi"><span>Retido na NF</span><b>{brl(soma(dados.apur, (a) => a.retido))}</b></div>
          <div className={'kpi' + (soma(dados.apur, (a) => a.a_recolher) > 0 ? ' destaque' : '')}><span>A recolher</span><b>{brl(soma(dados.apur, (a) => a.a_recolher))}</b></div>
        </div>
        {ativo && Math.abs(part - 100) > 0.005 && <p className="erro">A participação dos municípios vigentes soma {num(part)}%, e não 100%. Ajuste em “ISS por município”, senão parte do faturamento fica sem ISS ou é tributada duas vezes.</p>}
        <div className="rolagem"><table>
          <thead><tr><th>Tributo</th><th className="dir">Base de cálculo</th><th className="dir">Alíquota</th><th className="dir">Devido</th><th className="dir">Retido na NF</th><th className="dir">A recolher</th><th>Vencimento</th><th>Guia</th></tr></thead>
          <tbody>{dados.apur.map((a) => <tr key={a.chave}><td>{a.tributo}</td><td className="dir">{brl(a.base)}</td><td className="dir">{pc(a.aliquota)}</td><td className="dir">{brl(a.devido)}</td><td className="dir">{Number(a.retido) ? brl(a.retido) : '—'}</td>
            <td className="dir"><b>{brl(a.a_recolher)}</b></td><td>{dataBR(a.vencimento)}</td><td>{dados.guias.includes(a.chave) ? <Selo tom="ok">em contas a pagar</Selo> : Number(a.a_recolher) > 0 ? <Selo tom="alerta">a gerar</Selo> : '—'}</td></tr>)}
            {!dados.apur.length && <tr><td colSpan="8" className="vazio">{ativo ? 'Sem regra vigente neste mês.' : 'Configure ao menos um município para apurar por tributo.'}</td></tr>}
            {dados.apur.length > 1 && <tr className="total"><td colSpan="3">Total</td><td className="dir">{brl(soma(dados.apur, (a) => a.devido))}</td><td className="dir">{brl(soma(dados.apur, (a) => a.retido))}</td><td className="dir">{brl(soma(dados.apur, (a) => a.a_recolher))}</td><td colSpan="2" /></tr>}</tbody>
        </table></div>
        <p className="nota">A base é o faturamento da medição do mês (a prévia, enquanto a NF não sai). No ISS, a NF com material aplicado destacado (informado em Financeiro → Contas a receber → Retenções) entra pelo valor menos o material; as demais, com a dedução percentual do município. O ISS retido é distribuído pela participação de cada município; IR e PIS/COFINS/CSLL retidos abatem os federais. O INSS retido não entra aqui: é compensado na guia da folha.</p>
      </section>}

      {aba === 'mun' && <><p className="nota">Um município por linha. A participação é a parte do faturamento da obra tributada naquele município (a soma dos vigentes deve dar 100%). A dedução de materiais reduz a base do ISS quando a lei municipal permite. Alíquota efetiva hoje: <b>{pc(dados.pctHoje)}</b>.</p>
        <Crud table="imp_municipios" titulo={'Municípios de ' + obra.codigo} filter={{ obra_id: obra.id }} order="municipio" aoMudar={mudou} cols={[
          { k: 'municipio', label: 'Município', req: true }, { k: 'iss_aliquota', label: 'ISSQN (%)', type: 'number', req: true }, { k: 'deducao_materiais_pct', label: 'Dedução de materiais (% da base)', type: 'number', def: 0 },
          { k: 'participacao_pct', label: 'Participação no faturamento (%)', type: 'number', req: true, def: 100 }, { k: 'dia_vencimento', label: 'Dia de vencimento da guia', type: 'number', def: 10 }, ...vig.map((v) => ({ ...v, hide: v.k === 'vigencia_ini' ? false : false }))]} /></>}
      {aba === 'fed' && <><p className="nota">Valem para todas as obras do mesmo tipo. Em obra há materiais descontados da base e o imposto efetivo é menor; em projeto o imposto incide sobre todo o serviço. Você pode abrir a referência em PIS, COFINS, IRPJ e CSLL, uma linha por tributo.</p>
        <Crud table="imp_federais" titulo="Tributos federais sobre o faturamento" order="tipo_obra" aoMudar={mudou} cols={[
          { k: 'tipo_obra', label: 'Tipo', type: 'select', req: true, def: obra.tipo, options: [{ v: 'obra', l: 'Obra' }, { v: 'projeto', l: 'Projeto' }] }, { k: 'descricao', label: 'Tributo', req: true },
          { k: 'regime', label: 'Regime tributário', type: 'select', options: ['Lucro presumido', 'Lucro real', 'Simples Nacional', 'Consórcio / SCP'].map((v) => ({ v, l: v })), fmt: (v) => v || 'Todos', dica: 'Em branco = vale para qualquer regime. Havendo linha do regime da obra, só ela é usada.' },
          { k: 'aliquota', label: 'Alíquota (%)', type: 'number', req: true }, { k: 'dia_vencimento', label: 'Dia de vencimento da guia', type: 'number', def: 25 }, ...vig]} /></>}
      {aba === 'adm' && <><p className="nota">Taxa de administração central aplicada sobre o faturamento no resultado do mês. Sem nenhuma linha aqui, vale a taxa do planejamento aprovado do ano. Uma linha com obra vale só para ela e prevalece sobre a geral. Para mudar a taxa, crie uma linha nova a partir do primeiro mês em aberto: meses já fechados não podem ser alcançados.</p>
        <Crud table="adm_central_taxas" titulo="Taxa de administração central por vigência" order="vigencia_ini" asc={false} aoMudar={mudou} cols={[
          { k: 'obra_id', label: 'Abrangência', type: 'select', options: [{ v: obra.id, l: 'Só ' + obra.codigo }], fmt: (v) => (v ? (v === obra.id ? 'Só ' + obra.codigo : 'Outra obra') : 'Todas as obras'), dica: 'Em branco = todas as obras.' },
          { k: 'pct', label: 'Taxa (%)', type: 'number', req: true }, { k: 'vigencia_ini', label: 'Vigência a partir de', type: 'date', req: true, def: () => new Date().toISOString().slice(0, 8) + '01' }, vig[1], { k: 'obs', label: 'Observação' }, { k: 'criado_por', label: 'Registrado por', ro: true }]} /></>}
      {aba === 'ret' && <><p className="nota">Alíquotas que o cliente retém na NF de serviço. Servem para sugerir os valores em Financeiro → Contas a receber → Retenções; o financeiro confere e pode alterar. Com o cliente e o tipo em branco, a regra vale para todos. Uma regra por tipo de cliente (o tipo é informado no cadastro da obra) tem prioridade sobre a geral, e uma regra com o nome do cliente tem prioridade sobre as duas.</p>
        <Crud table="imp_retencoes" titulo="Retenções na fonte" order="tributo" aoMudar={mudou} cols={[
          { k: 'cliente', label: 'Cliente', dica: `Exatamente como no cadastro da obra (ex.: ${obra.cliente || 'GOINFRA'}). Em branco = todos.`, fmt: (v) => v || 'Todos' },
          { k: 'tipo_cliente', label: 'Tipo de cliente', type: 'select', options: TIPOS_CLIENTE, fmt: (v) => TIPOS_CLIENTE.find((x) => x.v === v)?.l || 'Todos', dica: 'Em branco = qualquer tipo.' },
          { k: 'tributo', label: 'Tributo', type: 'select', req: true, options: [['iss', 'ISS'], ['inss', 'INSS'], ['ir', 'IR'], ['pcc', 'PIS/COFINS/CSLL']].map(([v, l]) => ({ v, l })) },
          { k: 'aliquota', label: 'Alíquota (%)', type: 'number', req: true }, { k: 'base_pct', label: 'Base (% do valor da NF)', type: 'number', def: 100, dica: 'Ex.: 50 quando só a mão de obra é base do INSS.' }, ...vig]} /></>}
    </>
  )
}
