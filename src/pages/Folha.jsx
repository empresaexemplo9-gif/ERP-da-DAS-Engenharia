import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Modal, Carregando, Selo, brl, num, mesBR, dataBR, hojeISO, soma, tentar, confirmar } from '../lib/util'
import { useApp } from '../App'

export default function Folha() {
  const { obra } = useApp()
  const [mes, setMes] = useState(null); const [aba, setAba] = useState('folha'); const [hol, setHol] = useState(null); const [ano, setAno] = useState(new Date().getFullYear())
  useEffect(() => { q(sb.rpc('ponto_competencia', { p_obra: obra.id, p_data: hojeISO() })).then((c) => setMes(String(c).slice(0, 7))).catch(() => setMes(hojeISO().slice(0, 7))) }, [obra.id])
  const comp = mes ? mes + '-01' : null
  const { dados, erro, recarregar } = useDados(async () => {
    if (!comp) return null
    const [itens, periodo, cols, par] = await Promise.all([
      q(sb.from('folha_itens').select('*').eq('obra_id', obra.id).eq('competencia', comp)),
      q(sb.from('ponto_periodos').select('*').eq('obra_id', obra.id).eq('competencia', comp).maybeSingle()),
      q(sb.from('colaboradores').select('id, nome, chapa, tipo, servico').eq('obra_id', obra.id)),
      q(sb.from('folha_parametros').select('*').eq('ano', Number(mes.slice(0, 4))).maybeSingle()),
    ])
    return { itens: itens.map((i) => ({ ...i, c: cols.find((c) => c.id === i.colaborador_id) || {} })).sort((a, b) => (a.c.nome || '').localeCompare(b.c.nome || '')), periodo, par }
  }, [obra.id, comp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const st = dados.periodo?.status || 'aberto'
  const T = (k) => soma(dados.itens, (i) => i[k])
  const calcular = () => tentar(async () => { await q(sb.rpc('folha_calcular', { p_obra: obra.id, p_comp: comp })) }, recarregar, 'Folha calculada.')
  const fechar = async () => (await confirmar(`A folha de ${mesBR(comp)} será fechada: o ponto do período fica bloqueado e o custo de pessoal (${brl(T('custo_total'))}) é lançado na obra por serviço e centro de custo.`, { titulo: 'Fechar a folha', ok: 'Fechar folha' })) &&
    tentar(() => q(sb.rpc('folha_fechar', { p_obra: obra.id, p_comp: comp })), recarregar, 'Folha fechada e custo de pessoal gerado.')
  const exemplo = dados.itens.some((i) => i.exemplo) || dados.par?.exemplo
  const L = ({ r, v, neg }) => (Number(v) ? <tr><td>{r}</td><td className={'dir ' + (neg ? 'neg' : '')}>{neg ? '−' : ''}{brl(v)}</td></tr> : null)

  return (
    <>
      <div className="abas">{[['folha', 'Folha do mês'], ['tab', 'Tabelas e encargos']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {aba === 'folha' && <>
        <section className="bloco">
          <div className="bloco-topo"><h3>Folha de {mesBR(comp)} · {obra.codigo} {st === 'folha_fechada' ? <Selo tom="ok">Fechada por {dados.periodo.fechado_por}</Selo> : st === 'aprovado' ? <Selo tom="azul">Ponto aprovado</Selo> : <Selo tom="alerta">Ponto ainda não aprovado</Selo>}</h3>
            <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês da folha" />
            {st === 'aprovado' && <button className={dados.itens.length ? 'sec' : ''} onClick={calcular}>{dados.itens.length ? 'Recalcular' : 'Calcular folha'}</button>}
            {st === 'aprovado' && dados.itens.length > 0 && <button onClick={fechar}>Fechar folha → custo</button>}
            <button className="sec" onClick={() => window.print()}>Imprimir</button></div>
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
            <thead><tr><th>Chapa</th><th>Colaborador</th><th className="dir">Dias</th><th className="dir">Salário</th><th className="dir">HE 50%</th><th className="dir">HE 100%</th><th className="dir">DSR</th><th className="dir">Gratif.</th><th className="dir">Reemb.</th>
              <th className="dir">Bruto</th><th className="dir">INSS</th><th className="dir">IRRF</th><th className="dir">Descontos</th><th className="dir">Líquido</th><th className="dir">Encargos</th><th className="dir">Custo</th></tr></thead>
            <tbody>{dados.itens.map((i) => <tr key={i.colaborador_id} className="clicavel" onClick={() => setHol(i)}><td>{i.c.chapa}</td><td>{i.c.nome}</td><td className="dir">{num(i.dias_pagos)}</td><td className="dir">{brl(i.v_salario)}</td>
              <td className="dir">{brl(i.v_he50)}<br /><small className="nota">{num(i.he50_h)} h</small></td><td className="dir">{brl(i.v_he100)}<br /><small className="nota">{num(i.he100_h)} h</small></td><td className="dir">{brl(i.v_dsr)}</td>
              <td className="dir">{brl(i.v_gratificacao)}</td><td className="dir">{brl(i.v_reembolso)}</td><td className="dir"><b>{brl(i.bruto)}</b></td><td className="dir">{brl(i.inss)}</td><td className="dir">{brl(i.irrf)}</td><td className="dir">{brl(i.v_desconto)}</td>
              <td className="dir"><b>{brl(i.liquido)}</b></td><td className="dir">{brl(i.encargos)}</td><td className="dir">{brl(i.custo_total)}</td></tr>)}
              {!dados.itens.length && <tr><td colSpan="16" className="vazio">Folha ainda não calculada para este mês.</td></tr>}
              {dados.itens.length > 0 && <tr className="total"><td colSpan="3">Total</td>{['v_salario', 'v_he50', 'v_he100', 'v_dsr', 'v_gratificacao', 'v_reembolso', 'bruto', 'inss', 'irrf', 'v_desconto', 'liquido', 'encargos', 'custo_total'].map((k) => <td key={k} className="dir">{brl(T(k))}</td>)}</tr>}</tbody>
          </table></div>
          <p className="nota">Clique num colaborador para ver o holerite. Mês comercial de 30 dias; hora = salário ÷ 220; DSR sobre horas extras = valor das extras ÷ dias úteis × domingos e feriados do período.</p></section>
      </>}
      {aba === 'tab' && <>
        <label className="linha">Ano <input type="number" value={ano} onChange={(e) => setAno(Number(e.target.value))} style={{ width: 100 }} /></label>
        <p className="aviso">Tabelas cadastráveis, atualizadas todo ano pelo DP com orientação da contabilidade. Enquanto “exemplo” estiver marcado, a folha do ano não pode ser fechada.</p>
        <Crud table="folha_parametros" pk="ano" titulo="Encargos da empresa e parâmetros" order="ano" podeExcluir={false} aoMudar={recarregar} cols={[
          { k: 'ano', label: 'Ano', type: 'number', req: true, fmt: (v) => v }, { k: 'inss_patronal_pct', label: 'INSS patronal (%)', type: 'number', def: 20 }, { k: 'rat_pct', label: 'RAT × FAP (%)', type: 'number', def: 3 },
          { k: 'terceiros_pct', label: 'Terceiros (%)', type: 'number', def: 5.8 }, { k: 'fgts_pct', label: 'FGTS (%)', type: 'number', def: 8 }, { k: 'prov_ferias_pct', label: 'Provisão de férias (%)', type: 'number', def: 11.11 },
          { k: 'prov_13_pct', label: 'Provisão de 13º (%)', type: 'number', def: 8.33 }, { k: 'deducao_dependente', label: 'Dedução por dependente no IRRF (R$)', type: 'money', def: 0 },
          { k: 'exemplo', label: 'Valores de exemplo (não conferidos)', type: 'bool', def: true }]} />
        {['inss', 'irrf'].map((t) => <Crud key={t + ano} table="folha_faixas" titulo={(t === 'inss' ? 'Tabela do INSS (progressiva por faixa) de ' : 'Tabela do IRRF de ') + ano} filter={{ ano, tipo: t }} order="ate" cols={[
          { k: 'ate', label: 'Até (R$)', type: 'money', dica: t === 'inss' ? 'A última faixa é o teto.' : 'Em branco = acima da última faixa.', fmt: (v) => (v == null ? 'Acima' : brl(v)) },
          { k: 'aliquota', label: 'Alíquota (%)', type: 'number', req: true }, ...(t === 'irrf' ? [{ k: 'deduzir', label: 'Parcela a deduzir (R$)', type: 'money', def: 0 }] : [])]} />)}
      </>}
      {hol && <Modal titulo={`Holerite · ${hol.c.chapa} · ${hol.c.nome}`} onClose={() => setHol(null)}>
        <p className="nota">{obra.codigo} · folha de {mesBR(comp)} · salário-base {brl(hol.salario_base)} · {num(hol.dias_pagos)} dias pagos{hol.faltas ? ` · ${hol.faltas} falta(s)` : ''}</p>
        {hol.exemplo && <p className="erro">Calculado com tabelas de exemplo: não usar para pagamento.</p>}
        <table><thead><tr><th>Proventos</th><th className="dir">Valor</th></tr></thead><tbody>
          <L r="Salário" v={hol.v_salario} /><L r={`Horas extras a 50% (${num(hol.he50_h)} h)`} v={hol.v_he50} /><L r={`Horas extras a 100% (${num(hol.he100_h)} h)`} v={hol.v_he100} />
          <L r="DSR sobre horas extras" v={hol.v_dsr} /><L r="Gratificações e prêmios" v={hol.v_gratificacao} /><L r="Reembolso de passagem e alimentação" v={hol.v_reembolso} />
          <tr className="total"><td>Total de proventos</td><td className="dir">{brl(hol.bruto)}</td></tr></tbody></table>
        <table><thead><tr><th>Descontos</th><th className="dir">Valor</th></tr></thead><tbody>
          <L r="INSS" v={hol.inss} neg /><L r="IRRF" v={hol.irrf} neg /><L r="Outros descontos" v={hol.v_desconto} neg />
          <tr className="total"><td>Líquido a receber</td><td className="dir">{brl(hol.liquido)}</td></tr></tbody></table>
        {Number(hol.acima_h) > 0 && <p className="aviso">{num(hol.acima_h)} h acima do limite diário neste período, pagas como hora extra.</p>}
        <p className="nota">FGTS do mês: {brl(hol.fgts)} · Encargos e provisões da empresa: {brl(hol.encargos)} · Custo total para a obra: {brl(hol.custo_total)}</p>
        <div className="form-acoes"><button className="sec" onClick={() => window.print()}>Imprimir</button></div>
      </Modal>}
    </>
  )
}
