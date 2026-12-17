import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useState } from 'react'
import { useDados, hojeISO, mesBR, Carregando, num, brl, dataBR, fimDoMes, soma, Selo } from '../lib/util'
import { useApp } from '../App'

export default function Producao() {
  const { obra, servicos } = useApp()
  const { dados: frentes } = useDados(() => q(sb.from('equipes').select('nome, servico').eq('obra_id', obra.id).eq('ativo', true).order('nome')), [obra.id])
  const { dados: itens } = useDados(() => q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo')), [obra.id])
  const { dados: mat } = useDados(async () => { const [ins, deps, eqs] = await Promise.all([q(sb.from('insumos').select('*').eq('estoque', true).order('descricao')), q(sb.from('depositos').select('*').eq('obra_id', obra.id).eq('ativo', true).order('nome')), sb.from('equipamentos').select('id, codigo, descricao').eq('ativo', true).order('codigo').then((r) => r.data || [])]); return { ins, deps, eqs } }, [obra.id])
  const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0)
  // relatórios do mês: produção lançada, meta do plano aprovado, horas extras por equipe e consumo de materiais
  const { dados: rel } = useDados(async () => { const ini = mes + '-01', fim = fimDoMes(mes + '-01')
    const [prod, plano, he, cons] = await Promise.all([q(sb.from('producao').select('data, servico, frente, lado, estaca_ini, estaca_fim, km_ini, km_fim, quantidade, unidade').eq('obra_id', obra.id).gte('data', ini).lte('data', fim).order('data')),
      sb.from('v_plan_servicos').select('servico, unidade, producao_dia').eq('obra_id', obra.id).eq('ano', Number(mes.slice(0, 4))).eq('status', 'aprovado').then((r) => r.data || []),
      sb.rpc('prod_he', { p_obra: obra.id, p_ini: ini, p_fim: fim }).then((r) => r.data || []), sb.rpc('consumo_materiais', { p_obra: obra.id, p_ini: ini, p_fim: fim }).then((r) => r.data || [])])
    return { prod, plano, he, cons } }, [obra.id, mes, n])
  if (!itens || !mat) return <Carregando />
  const item = (id) => itens.find((i) => i.id === id)
  // 1 estaca = 20 m; a quantidade é calculada pelas dimensões quando não é digitada
  const calcular = (r) => {
    const it = item(r.item_id)
    if (it) { r.servico = it.servico; r.unidade = it.unidade }
    if (r.estaca_ini != null && r.estaca_fim != null && r.estaca_ini !== '' && r.estaca_fim !== '') r.comprimento = Math.abs(r.estaca_fim - r.estaca_ini) * 20
    else if (r.km_ini != null && r.km_fim != null && r.km_ini !== '' && r.km_fim !== '') r.comprimento = Math.abs(r.km_fim - r.km_ini) * 1000
    if ((r.quantidade == null) && r.estaca_ini != null && r.estaca_fim != null) {
      const comp = (r.estaca_fim - r.estaca_ini) * 20
      const u = (r.unidade || '').toLowerCase()
      if (u === 'm') r.quantidade = comp
      else if (u === 'm²' || u === 'm2') r.quantidade = comp * (r.largura || 0)
      else if (u === 'm³' || u === 'm3') r.quantidade = comp * (r.largura || 0) * (r.espessura || 0)
    }
    if ((r.insumo_id || r.material_qtd || r.deposito_id) && !(r.insumo_id && r.material_qtd && r.deposito_id)) throw new Error('Para dar baixa no estoque, informe o material, a quantidade aplicada e o depósito de origem.')
    if (r.quantidade == null) throw new Error('Informe a quantidade (ou estacas e dimensões para o cálculo).')
    if (r.mes_previsto_medicao) r.mes_previsto_medicao = r.mes_previsto_medicao.slice(0, 7) + '-01'
    return r
  }
  return (
    <>
      <p className="nota">Lançamento diário do controller a partir da ficha do apontador. Produção executada não equivale a item medido: a medição é feita em “Medição do cliente”.</p>
      <Crud table="producao" titulo="Produção diária" filter={{ obra_id: obra.id }} order="data" asc={false} antesSalvar={calcular} aoMudar={() => setN(n + 1)} cols={[
        { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO },
        { k: 'item_id', label: 'Item do contrato', type: 'select', options: itens.map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao} (${i.unidade})` })),
          aoEscolher: (v) => (item(v) ? { servico: item(v).servico, unidade: item(v).unidade } : {}) },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
        { k: 'frente', label: 'Frente / equipe', lista: (frentes || []).map((f) => f.nome), dica: 'Escolha uma equipe da obra ou digite outra frente.' },
        { k: 'lado', label: 'Lado', type: 'select', hide: true, options: ['LD', 'LE', 'Eixo'].map((v) => ({ v, l: v })) },
        { k: 'estaca_ini', label: 'Estaca inicial', type: 'number', hide: true }, { k: 'estaca_fim', label: 'Estaca final', type: 'number', hide: true },
        { k: 'km_ini', label: 'Km inicial', type: 'number', hide: true }, { k: 'km_fim', label: 'Km final', type: 'number', hide: true },
        { k: 'largura', label: 'Largura (m)', type: 'number', hide: true }, { k: 'espessura', label: 'Espessura (m)', type: 'number', hide: true },
        { k: 'equipamento_id', label: 'Equipamento principal', type: 'select', hide: true, options: mat.eqs.map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })) },
        { k: 'quantidade', label: 'Quantidade', type: 'number', dica: 'Em branco: calcula por estacas (1 estaca = 20 m) × largura × espessura.' },
        { k: 'unidade', label: 'Un', def: 'un' },
        { k: 'mes_previsto_medicao', label: 'Mês previsto de medição', type: 'date', fmt: (v) => (v ? mesBR(v) : '—'), dica: 'Preencha quando for executado e não medido (revisão em análise).' },
        { k: 'insumo_id', label: 'Material aplicado', type: 'select', hide: true, options: mat.ins.map((i) => ({ v: i.id, l: `${i.descricao} (${i.unidade_consumo || i.unidade})` })), dica: 'Dá baixa no estoque físico do depósito.' },
        { k: 'material_qtd', label: 'Quantidade de material', type: 'number', hide: true }, { k: 'deposito_id', label: 'Depósito de origem', type: 'select', hide: true, options: mat.deps.map((d) => ({ v: d.id, l: d.nome })) },
        { k: 'conferido', label: 'Conferido', type: 'bool' }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true },
      ]} />
      {rel && <>
        <section className="bloco"><div className="bloco-topo"><h3>Produção de {mesBR(mes + '-01')} por dia e frente × meta do plano</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês dos relatórios" /></div>
          <div className="rolagem" style={{ maxHeight: 420 }}><table><thead><tr><th>Data</th><th>Serviço</th><th>Frente</th><th className="dir">Executado</th><th className="dir">Meta do dia (plano)</th><th className="dir">% da meta</th></tr></thead>
            <tbody>{Object.values(rel.prod.reduce((m, p) => { const k = p.data + '|' + p.servico + '|' + (p.frente || '') + '|' + p.unidade; m[k] = m[k] || { ...p, quantidade: 0 }; m[k].quantidade += Number(p.quantidade); return m }, {})).map((p, i) => { const pl = rel.plano.find((x) => x.servico === p.servico && (x.unidade || '').toLowerCase() === (p.unidade || '').toLowerCase()); const meta = Number(pl?.producao_dia) || 0; const pc = meta ? p.quantidade / meta * 100 : null
              return <tr key={i}><td>{dataBR(p.data)}</td><td>{p.servico}</td><td>{p.frente || '—'}</td><td className="dir">{num(p.quantidade)} {p.unidade}</td><td className="dir">{meta ? num(meta) : '—'}</td><td className="dir">{pc == null ? '—' : <Selo tom={pc >= 100 ? 'ok' : pc >= 85 ? 'alerta' : 'ruim'}>{num(pc, 0)}%</Selo>}</td></tr> })}
              {!rel.prod.length && <tr><td colSpan="6" className="vazio">Nenhuma produção lançada neste mês.</td></tr>}</tbody></table></div>
          <p className="nota">A meta do dia é a produção por dia do planejamento aprovado do ano, na mesma unidade. Quando a frente não foi a única do serviço no dia, compare a soma do dia.</p></section>
        <section className="bloco"><div className="bloco-topo"><h3>Avanço físico por trecho</h3></div>
          <div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Serviço</th><th>Lado</th><th className="dir">De (estaca ou km)</th><th className="dir">Até</th><th className="dir">Extensão (m)</th><th>Data</th></tr></thead>
            <tbody>{rel.prod.filter((p) => (p.estaca_ini != null && p.estaca_fim != null) || (p.km_ini != null && p.km_fim != null)).sort((a, b) => a.servico.localeCompare(b.servico) || (a.estaca_ini ?? a.km_ini * 50) - (b.estaca_ini ?? b.km_ini * 50)).map((p, i) => { const est = p.estaca_ini != null && p.estaca_fim != null
              return <tr key={i}><td>{p.servico}</td><td>{p.lado || '—'}</td><td className="dir">{est ? 'est. ' + num(p.estaca_ini) : 'km ' + num(p.km_ini, 3)}</td><td className="dir">{est ? 'est. ' + num(p.estaca_fim) : 'km ' + num(p.km_fim, 3)}</td><td className="dir">{num(est ? Math.abs(p.estaca_fim - p.estaca_ini) * 20 : Math.abs(p.km_fim - p.km_ini) * 1000)}</td><td>{dataBR(p.data)}</td></tr> })}
              {!rel.prod.some((p) => p.estaca_ini != null || p.km_ini != null) && <tr><td colSpan="6" className="vazio">Nenhuma produção deste mês tem estacas ou km informados.</td></tr>}</tbody></table></div></section>
        <section className="bloco"><div className="bloco-topo"><h3>Produção × horas extras por equipe</h3></div>
          {(() => { const mediaHE = rel.he.length ? soma(rel.he, (x) => x.he_media) / rel.he.length : 0
            return <><div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Data</th><th>Equipe</th><th className="dir">Pessoas</th><th className="dir">Horas extras</th><th className="dir">Média por pessoa</th><th className="dir">Produção da frente</th><th className="dir">Horas produtivas</th><th>Motivo de não produzir</th><th /></tr></thead>
              <tbody>{[...rel.he].sort((a, b) => a.data.localeCompare(b.data) || a.equipe.localeCompare(b.equipe)).map((x, i) => { const alto = Number(x.he_media) > Math.max(mediaHE * 1.3, 0.5) && !Number(x.producao) && !x.motivo_sem_producao
                return <tr key={i}><td>{dataBR(x.data)}</td><td>{x.equipe}</td><td className="dir">{x.pessoas}</td><td className="dir">{num(x.he_total)}</td><td className="dir">{num(x.he_media)}</td><td className="dir">{Number(x.producao) ? `${num(x.producao)} ${x.unidades || ''}` : '—'}</td><td className="dir">{x.horas_produtivas != null ? num(x.horas_produtivas) + ' h' : '—'}</td><td>{x.motivo_sem_producao || ''}</td><td>{alto && <Selo tom="ruim">hora extra alta sem produção lançada</Selo>}</td></tr> })}
                {!rel.he.length && <tr><td colSpan="9" className="vazio">Sem ponto lançado para equipes neste mês.</td></tr>}</tbody></table></div>
              <p className="nota">Só totais por equipe: nenhum dado individual do ponto aparece aqui. A produção é a lançada com a frente igual ao nome da equipe. Destaque: média de horas extras bem acima da média do mês em dia sem produção da frente.</p></> })()}</section>
        <section className="bloco"><div className="bloco-topo"><h3>Consumo de materiais: taxa do plano × taxa de campo</h3></div>
          <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Material</th><th className="dir">Produção</th><th className="dir">Aplicado</th><th className="dir">Taxa de campo</th><th className="dir">Taxa do plano</th><th className="dir">Diferença (qtd)</th><th className="dir">Diferença (R$)</th></tr></thead>
            <tbody>{rel.cons.map((c, i) => <tr key={i}><td>{c.servico}</td><td>{c.insumo}</td><td className="dir">{num(c.producao)}</td><td className="dir">{num(c.aplicado)} {c.unidade}</td><td className="dir">{num(c.taxa_campo, 4)}</td><td className="dir">{c.taxa_plano == null ? <Selo tom="alerta">sem vínculo no plano</Selo> : num(c.taxa_plano, 4)}</td>
              <td className={'dir ' + (c.diferenca_qtd > 0 ? 'neg' : c.diferenca_qtd < 0 ? 'pos' : '')}>{c.diferenca_qtd == null ? '—' : num(c.diferenca_qtd)}</td><td className={'dir ' + (c.diferenca_valor > 0 ? 'neg' : c.diferenca_valor < 0 ? 'pos' : '')}>{c.diferenca_valor == null ? '—' : brl(c.diferenca_valor)}</td></tr>)}
              {!rel.cons.length && <tr><td colSpan="8" className="vazio">Nenhuma produção deste mês teve material aplicado informado.</td></tr>}</tbody></table></div>
          <p className="nota">Taxa de campo = material aplicado ÷ produção. A taxa do plano vem do recurso “por unidade de serviço” do planejamento aprovado, vinculado ao insumo no fechamento mensal (seção de preços). Diferença positiva = consumiu mais que o planejado.</p></section>
      </>}
    </>
  )
}
