import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useState } from 'react'
import { useDados, hojeISO, mesBR, Carregando, Erro, num, brl, pct, dataBR, fimDoMes, soma, Selo, MESES, tentar, perguntar, avisar } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'

export default function Producao() {
  const { obra, servicos, eh, regra } = useApp()
  const topo = regra ? regra('topografia_modo', 'nenhum') : 'nenhum'
  const eng = eh('engenheiro', 'diretor')   // conferência e mês previsto de medição são do engenheiro
  const { dados: frentes } = useDados(() => q(sb.from('equipes').select('nome, servico').eq('obra_id', obra.id).eq('ativo', true).order('nome')), [obra.id])
  const { dados: itens } = useDados(() => q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo')), [obra.id])
  const { dados: mat } = useDados(async () => { const [ins, deps, eqs, sm, proj] = await Promise.all([q(sb.from('insumos').select('*').eq('estoque', true).order('descricao')), q(sb.from('depositos').select('*').eq('obra_id', obra.id).eq('ativo', true).order('nome')), sb.from('equipamentos').select('id, codigo, descricao').eq('ativo', true).order('codigo').then((r) => r.data || []), sb.from('servico_materiais').select('servico, insumo_id').then((r) => r.data || []), sb.from('obra_servicos').select('servico, espessura_proj_cm, densidade, largura_pista').eq('obra_id', obra.id).then((r) => r.data || [])]); return { ins, deps, eqs, sm, proj } }, [obra.id])
  const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0)
  // aviso no próprio lançamento: quantidade ou espessura aplicada diferente da prevista no projeto do serviço (Cadastros → Serviços)
  const avisoPrevisto = (e) => { const pj = (mat?.proj || []).find((x) => x.servico === e.servico); const nn = (v) => Number(String(v ?? '').replace(',', '.')) || 0
    const ext = nn(e.estaca_fim) > nn(e.estaca_ini) ? (nn(e.estaca_fim) - nn(e.estaca_ini)) * (Number(obra.estaca_m) || 20) : nn(e.km_fim) > nn(e.km_ini) ? (nn(e.km_fim) - nn(e.km_ini)) * 1000 : 0
    if (!pj || !ext || !nn(e.largura)) return null
    const tol = (Number(obra.desvio_pct) || 5) / 100; const espP = nn(pj.espessura_proj_cm) / 100; const area = ext * nn(e.largura); const av = []
    if (espP && nn(e.espessura) && Math.abs(nn(e.espessura) - espP) / espP > tol) av.push(`Espessura aplicada de ${num(nn(e.espessura) * 100, 1)} cm; o projeto prevê ${num(espP * 100, 1)} cm.`)
    const un = String(e.unidade || '').toLowerCase(); const prev = !espP ? 0 : un === 't' && nn(pj.densidade) ? area * espP * nn(pj.densidade) : un === 'm³' || un === 'm3' ? area * espP : 0
    if (prev && nn(e.quantidade) && Math.abs(nn(e.quantidade) - prev) / prev > tol) av.push(`Quantidade lançada de ${num(nn(e.quantidade), 2)} ${e.unidade}; o previsto para ${num(area, 0)} m² é ${num(prev, 2)} ${e.unidade} (${nn(e.quantidade) > prev ? 'excesso' : 'falta'} de ${num(Math.abs(nn(e.quantidade) - prev), 2)}).`)
    return av.length ? <small className="aviso" role="status" style={{ display: 'block' }}>{av.join(' ')} O lançamento é aceito; confira antes de salvar.</small> : null }
  const [libN, setLibN] = useState(0)
  const { dados: libs } = useDados(() => todos(() => sb.from('frente_liberacoes').select('servico, frente, data').eq('obra_id', obra.id).order('id')).catch(() => []), [obra.id, libN]); const nLib = (libs || []).length
  // mesma regra do banco: liberação do serviço até a data, para a frente do lançamento ou para todas (frente em branco)
  const liberada = (r) => (libs || []).some((l) => l.servico === r.servico && l.data <= r.data && (!String(l.frente || '').trim() || String(l.frente).trim().toLowerCase() === String(r.frente || '').trim().toLowerCase()))
  // relatórios do mês: produção lançada, meta do plano aprovado, horas extras por equipe e consumo de materiais
  const { dados: rel } = useDados(async () => { const ini = mes + '-01', fim = fimDoMes(mes + '-01')
    const [prod, plano, he, cons] = await Promise.all([todos(() => sb.from('producao').select('data, servico, frente, lado, estaca_ini, estaca_fim, km_ini, km_fim, quantidade, unidade, momento, item_id').eq('obra_id', obra.id).gte('data', ini).lte('data', fim).order('data').order('id')),
      q(sb.rpc('producao_eficiencia', { p_obra: obra.id, p_ini: ini, p_fim: fim })),
      todos(() => sb.rpc('prod_he', { p_obra: obra.id, p_ini: ini, p_fim: fim }).order('data').order('equipe')).catch(() => []), sb.rpc('consumo_materiais', { p_obra: obra.id, p_ini: ini, p_fim: fim }).then((r) => r.data || [])])
    return { prod, efic: plano, he, cons } }, [obra.id, mes, n])
  if (!itens || !mat) return <Carregando />
  const item = (id) => itens.find((i) => i.id === id)
  // 1 estaca = 20 m; a quantidade é calculada pelas dimensões quando não é digitada
  const calcular = (r) => {
    const it = item(r.item_id)
    if (it) { r.servico = it.servico; r.unidade = it.unidade }
    if (r.estaca_ini != null && r.estaca_fim != null && r.estaca_ini !== '' && r.estaca_fim !== '') r.comprimento = Math.abs(r.estaca_fim - r.estaca_ini) * (Number(obra.estaca_m) || 20)
    else if (r.km_ini != null && r.km_fim != null && r.km_ini !== '' && r.km_fim !== '') r.comprimento = Math.abs(r.km_fim - r.km_ini) * 1000
    // quantidade calculada pelo trecho: por estacas (20 m cada) ou por quilômetros
    const temEst = r.estaca_ini != null && r.estaca_fim != null && r.estaca_ini !== '' && r.estaca_fim !== '', temKm = r.km_ini != null && r.km_fim != null && r.km_ini !== '' && r.km_fim !== ''
    if ((r.quantidade == null) && (temEst || temKm)) {
      const comp = temEst ? Math.abs(r.estaca_fim - r.estaca_ini) * (Number(obra.estaca_m) || 20) : Math.abs(r.km_fim - r.km_ini) * 1000
      const u = (r.unidade || '').toLowerCase()
      if (u === 'm') r.quantidade = comp
      else if (u === 'm²' || u === 'm2') r.quantidade = comp * (r.largura || 0)
      else if (u === 'm³' || u === 'm3') r.quantidade = comp * (r.largura || 0) * (r.espessura || 0)
    }
    if ((r.insumo_id || r.material_qtd || r.deposito_id) && !(r.insumo_id && r.material_qtd && r.deposito_id)) throw new Error('Para dar baixa no estoque, informe o material, a quantidade aplicada e o depósito de origem.')
    if (r.quantidade == null) throw new Error('Informe a quantidade (ou estacas ou quilômetros e as dimensões para o cálculo).')
    if (r.mes_previsto_medicao) r.mes_previsto_medicao = r.mes_previsto_medicao.slice(0, 7) + '-01'
    if (topo === 'aviso' && r.servico && r.data && !liberada(r)) avisar(`Atenção: a topografia ainda não liberou ${r.frente ? 'a frente ' + r.frente : 'nenhuma frente'} para o serviço ${r.servico} em ${dataBR(r.data)}. O lançamento segue porque a regra da empresa só avisa.`, 'alerta')
    return r
  }
  const optMat = mat.ins.map((i) => ({ v: i.id, l: `${i.descricao} (${i.unidade_consumo || i.unidade})` }))
  const matDe = (servico) => (servico ? mat.sm.filter((m) => m.servico === servico).map((m) => m.insumo_id) : [])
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
        { k: 'quantidade', label: 'Quantidade', type: 'number', dica: 'Em branco: calcula por estacas (1 estaca = 20 m) × largura × espessura.', dicaDe: (e) => avisoPrevisto(e) },
        { k: 'unidade', label: 'Un', def: 'un' },
        { k: 'mes_previsto_medicao', label: 'Mês previsto de medição', type: 'date', ro: !eng, fmt: (v) => (v ? mesBR(v) : '—'), dica: 'Preencha quando for executado e não medido (revisão em análise). Informado pelo engenheiro.' },
        { k: 'insumo_id', label: 'Material aplicado', type: 'select', hide: true, options: optMat, dica: 'Dá baixa no estoque físico do depósito.',
          // só os materiais ligados ao serviço escolhido (Cadastros → Serviços); sem vínculo, a lista continua completa
          optionsDe: (e) => { const ids = matDe(e.servico); return !ids.length || e.__todosMat ? optMat : optMat.filter((o) => ids.includes(o.v) || o.v === e.insumo_id) },
          dicaDe: (e, set) => matDe(e.servico).length > 0 && <small>{e.__todosMat ? 'Mostrando todos os materiais de estoque. ' : `Mostrando só os materiais do serviço ${e.servico}. `}<button type="button" className="link" onClick={() => set({ ...e, __todosMat: !e.__todosMat })}>{e.__todosMat ? 'Mostrar só os do serviço' : 'Mostrar todos'}</button></small> },
        { k: 'material_qtd', label: 'Quantidade de material', type: 'number', hide: true }, { k: 'deposito_id', label: 'Depósito de origem', type: 'select', hide: true, options: mat.deps.map((d) => ({ v: d.id, l: d.nome })) },
        { k: 'conferido', label: 'Conferido pelo engenheiro', type: 'bool', ro: !eng }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true },
      ]} />
      {rel && <>
        <Crud table="producao_plano_dia" titulo={'Programação do dia · ' + mesBR(mes + '-01')} filter={{ obra_id: obra.id }} consulta={(c) => c.gte('data', mes + '-01').lte('data', fimDoMes(mes + '-01'))} order="data" asc={false} limite={200} chave={mes}
          podeEditar={eh('diretor', 'engenheiro', 'controller')} defaults={{ obra_id: obra.id }} aoMudar={() => setN((x) => x + 1)} vazio="Nenhuma quantidade programada neste mês: a eficiência usa a produção por dia do planejamento anual aprovado."
          cols={[{ k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() }, { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo + ' · ' + s.nome })), fmt: (x) => x },
            { k: 'quantidade', label: 'Quantidade planejada', type: 'number', req: true }, { k: 'unidade', label: 'Unidade', req: true, def: 'm²', dica: 'A mesma unidade do lançamento da produção (m², m³, t, m).' },
            { k: 'obs', label: 'Observação', hide: true }, { k: 'por', label: 'Programado por', ro: true }]} />
        <section className="bloco"><div className="bloco-topo"><h3>Eficiência de {mesBR(mes + '-01')}: executado ÷ planejado, por dia e serviço</h3><input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês dos relatórios" /></div>
          <div className="rolagem" style={{ maxHeight: 420 }}><table><thead><tr><th>Data</th><th>Serviço</th><th>Frente</th><th className="dir">Executado</th><th className="dir">Planejado</th><th>Origem do planejado</th><th className="dir">Eficiência</th></tr></thead>
            <tbody>{rel.efic.map((p, i) => <tr key={i}><td>{dataBR(p.data)}</td><td>{p.servico}</td><td>{p.frentes || '—'}</td><td className="dir">{num(p.executado)} {p.unidade}</td><td className="dir">{p.planejado != null ? num(p.planejado) : '—'}</td><td>{p.origem || <small className="nota">sem planejado</small>}</td>
              <td className="dir">{p.eficiencia == null ? '—' : <Selo tom={p.eficiencia >= 100 ? 'ok' : p.eficiencia >= 85 ? 'alerta' : 'ruim'}>{num(p.eficiencia, 0)}%</Selo>}</td></tr>)}
              {!rel.efic.length && <tr><td colSpan="7" className="vazio">Nenhuma produção lançada nem programada neste mês.</td></tr>}</tbody>
            {(() => { const g = {}; for (const p of rel.efic) if (p.planejado != null) { const k = p.servico + '|' + p.unidade; g[k] = g[k] || { servico: p.servico, unidade: p.unidade, ex: 0, pl: 0 }; g[k].ex += Number(p.executado); g[k].pl += Number(p.planejado) }
              return Object.values(g).length > 0 && <tfoot>{Object.values(g).map((x) => <tr key={x.servico + x.unidade}><td colSpan="3">{x.servico} no mês (dias com planejado)</td><td className="dir">{num(x.ex)} {x.unidade}</td><td className="dir">{num(x.pl)}</td><td /><td className="dir">{x.pl ? num(x.ex / x.pl * 100, 0) + '%' : '—'}</td></tr>)}</tfoot> })()}</table></div>
          <p className="nota">Eficiência = quantidade executada ÷ quantidade planejada. O planejado é a programação do dia (quadro acima); sem ela, vale a produção por dia do planejamento anual aprovado, na mesma unidade. Dia programado sem produção aparece com 0%.</p></section>
        <section className="bloco"><div className="bloco-topo"><h3>Avanço físico por trecho</h3></div>
          <div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Serviço</th><th>Lado</th><th className="dir">De (estaca ou km)</th><th className="dir">Até</th><th className="dir">Extensão (m)</th><th>Data</th></tr></thead>
            <tbody>{rel.prod.filter((p) => (p.estaca_ini != null && p.estaca_fim != null) || (p.km_ini != null && p.km_fim != null)).sort((a, b) => a.servico.localeCompare(b.servico) || (a.estaca_ini ?? a.km_ini * 50) - (b.estaca_ini ?? b.km_ini * 50)).map((p, i) => { const est = p.estaca_ini != null && p.estaca_fim != null
              return <tr key={i}><td>{p.servico}</td><td>{p.lado || '—'}</td><td className="dir">{est ? 'est. ' + num(p.estaca_ini) : 'km ' + num(p.km_ini, 3)}</td><td className="dir">{est ? 'est. ' + num(p.estaca_fim) : 'km ' + num(p.km_fim, 3)}</td><td className="dir">{num(est ? Math.abs(p.estaca_fim - p.estaca_ini) * (Number(obra.estaca_m) || 20) : Math.abs(p.km_fim - p.km_ini) * 1000)}</td><td>{dataBR(p.data)}</td></tr> })}
              {!rel.prod.some((p) => p.estaca_ini != null || p.km_ini != null) && <tr><td colSpan="6" className="vazio">Nenhuma produção deste mês tem estacas ou km informados.</td></tr>}</tbody></table></div></section>
        <section className="bloco"><div className="bloco-topo"><h3>Produção × horas extras por equipe</h3></div>
          {(() => { const mediaHE = rel.he.length ? soma(rel.he, (x) => x.he_media) / rel.he.length : 0
            // produção média da frente nos dias em que produziu: dia com hora extra alta e menos da metade disso também é destacado
            const mediaProd = {}; for (const x of rel.he) if (Number(x.producao) > 0) { const m = (mediaProd[x.equipe] ||= { s: 0, n: 0 }); m.s += Number(x.producao); m.n += 1 }
            return <><div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Data</th><th>Equipe</th><th className="dir">Pessoas</th><th className="dir">Horas extras</th><th className="dir">Média por pessoa</th><th className="dir">Produção da frente</th><th className="dir">Horas produtivas</th><th>Motivo de não produzir</th><th /></tr></thead>
              <tbody>{[...rel.he].sort((a, b) => a.data.localeCompare(b.data) || a.equipe.localeCompare(b.equipe)).map((x, i) => { const heAlta = Number(x.he_media) > Math.max(mediaHE * 1.3, 0.5), mp = mediaProd[x.equipe]
                const alto = heAlta && !Number(x.producao) && !x.motivo_sem_producao, baixo = heAlta && Number(x.producao) > 0 && mp && mp.n >= 2 && Number(x.producao) < 0.5 * (mp.s / mp.n)
                return <tr key={i}><td>{dataBR(x.data)}</td><td>{x.equipe}</td><td className="dir">{x.pessoas}</td><td className="dir">{num(x.he_total)}</td><td className="dir">{num(x.he_media)}</td><td className="dir">{Number(x.producao) ? `${num(x.producao)} ${x.unidades || ''}` : '—'}</td><td className="dir">{x.horas_produtivas != null ? num(x.horas_produtivas) + ' h' : '—'}</td><td>{x.motivo_sem_producao || ''}</td><td>{alto && <Selo tom="ruim">hora extra alta sem produção lançada</Selo>}{baixo && <Selo tom="alerta">hora extra alta com produção baixa ({num(Number(x.producao) / (mp.s / mp.n) * 100, 0)}% da média da frente)</Selo>}</td></tr> })}
                {!rel.he.length && <tr><td colSpan="9" className="vazio">Sem ponto lançado para equipes neste mês.</td></tr>}</tbody></table></div>
              <p className="nota">Só totais por equipe: nenhum dado individual do ponto aparece aqui. A produção é a lançada com a frente igual ao nome da equipe. Destaque para o engenheiro justificar: média de horas extras bem acima da média do mês em dia sem produção da frente, ou com produção abaixo da metade da média da própria frente. A justificativa é o motivo de não produzir informado no diário do dia.</p></> })()}</section>
        <section className="bloco"><div className="bloco-topo"><h3>Consumo de materiais: taxa do plano × taxa de campo</h3></div>
          <div className="rolagem"><table><thead><tr><th>Serviço</th><th>Material</th><th className="dir">Produção</th><th className="dir">Aplicado</th><th className="dir">Taxa de campo</th><th className="dir">Taxa do plano</th><th className="dir">Taxa do contrato</th><th className="dir">Diferença (qtd)</th><th className="dir">Diferença (R$)</th></tr></thead>
            <tbody>{rel.cons.map((c, i) => <tr key={i}><td>{c.servico}</td><td>{c.insumo}</td><td className="dir">{num(c.producao)}</td><td className="dir">{num(c.aplicado)} {c.unidade}</td><td className="dir">{num(c.taxa_campo, 4)}</td><td className="dir">{c.taxa_plano == null ? <Selo tom="alerta">sem vínculo no plano</Selo> : num(c.taxa_plano, 4)}</td><td className="dir">{(() => { const ts = [...new Set((itens || []).filter((i) => i.servico === c.servico && i.taxa_licitada != null).map((i) => Number(i.taxa_licitada)))]; return ts.length ? ts.map((t) => num(t, 4)).join(' / ') : '—' })()}</td>
              <td className={'dir ' + (c.diferenca_qtd > 0 ? 'neg' : c.diferenca_qtd < 0 ? 'pos' : '')}>{c.diferenca_qtd == null ? '—' : num(c.diferenca_qtd)}</td><td className={'dir ' + (c.diferenca_valor > 0 ? 'neg' : c.diferenca_valor < 0 ? 'pos' : '')}>{c.diferenca_valor == null ? '—' : brl(c.diferenca_valor)}</td></tr>)}
              {!rel.cons.length && <tr><td colSpan="9" className="vazio">Nenhuma produção deste mês teve material aplicado informado.</td></tr>}</tbody></table></div>
          <p className="nota">Taxa de campo = material aplicado ÷ produção. A taxa do contrato é a taxa licitada dos itens do serviço (tela Contrato). A taxa do plano vem do recurso “por unidade de serviço” do planejamento aprovado, vinculado ao insumo no fechamento mensal (seção de preços). Diferença positiva = consumiu mais que o planejado.</p></section>
        {(() => { const g = {}
          for (const p of rel.prod) { if (!Number(p.momento) || !Number(p.quantidade) || /km$/.test(String(p.unidade || '').toLowerCase().replace(/[^a-z0-9³]/g, ''))) continue;   // lançado em m³·km ou t·km: a quantidade já é o momento, sem volume para a média
            const it = (itens || []).find((i) => i.id === p.item_id); const k = p.servico + '|' + (it?.codigo || 'sem item')
            g[k] = g[k] || { servico: p.servico, item: it ? `${it.codigo} · ${it.descricao}` : '—', vol: 0, mom: 0, lic: it?.dt_licitada, un: p.unidade }; g[k].vol += Number(p.quantidade); g[k].mom += Number(p.momento) }
          const ls = Object.values(g); if (!ls.length) return null
          return <section className="bloco"><div className="bloco-topo"><h3>Distância de transporte: real × licitada</h3></div>
            <table><thead><tr><th>Serviço</th><th>Item do contrato</th><th className="dir">Volume transportado</th><th className="dir">Momento de transporte</th><th className="dir">Distância média real (km)</th><th className="dir">Distância licitada (km)</th><th className="dir">Diferença</th></tr></thead>
              <tbody>{ls.map((l, i) => { const dmt = l.mom / l.vol; const d = l.lic != null ? dmt - Number(l.lic) : null; return <tr key={i}><td>{l.servico}</td><td>{l.item}</td><td className="dir">{num(l.vol)} {l.un}</td><td className="dir">{num(l.mom)}</td><td className="dir">{num(dmt, 2)}</td><td className="dir">{l.lic != null ? num(l.lic, 2) : '—'}</td>
                <td className={'dir ' + (d > 0.05 ? 'neg' : d < -0.05 ? 'pos' : '')}>{d == null ? <Selo tom="alerta">sem distância no contrato</Selo> : num(d, 2)}</td></tr> })}</tbody></table>
            <p className="nota">Distância média real = momento de transporte ÷ volume das fichas de viagens conferidas no mês. A distância licitada vem do item do contrato (tela Contrato); a ficha precisa estar ligada ao item para comparar.</p></section> })()}
      </>}
      <ResumoMes obra={obra} mes={mes} n={n} />
      <FisicoAno obra={obra} ano={Number(mes.slice(0, 4))} mes={Number(mes.slice(5, 7))} />
      <NaoMedido obra={obra} />
      {(topo !== 'nenhum' || nLib > 0) && <><p className={topo === 'bloqueia' ? 'aviso' : 'nota'}>Liberação de frente pela topografia: {topo === 'bloqueia' ? 'a produção só é aceita em serviço e frente com liberação registrada até a data do lançamento.' : topo === 'aviso' ? 'a regra da empresa pede a liberação antes de produzir; ao gravar um lançamento em serviço e frente sem liberação, o sistema avisa e aceita.' : 'a regra está desligada; as liberações já registradas continuam aqui para consulta e exclusão.'} A regra é alterada em “Regras da empresa”.</p>
        <Crud table="frente_liberacoes" importavel={false} titulo="Frentes liberadas pela topografia" aoMudar={() => setLibN((x) => x + 1)} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="data" asc={false} podeEditar={eh('diretor', 'engenheiro')} cols={[
          { k: 'data', label: 'Liberada em', type: 'date', req: true, def: hojeISO }, { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
          { k: 'frente', label: 'Frente / equipe', lista: (frentes || []).map((f) => f.nome), dica: 'Em branco: vale para todas as frentes do serviço.' }, { k: 'estaca_ini', label: 'Estaca inicial', type: 'number' }, { k: 'estaca_fim', label: 'Estaca final', type: 'number' },
          { k: 'obs', label: 'Observação' }, { k: 'liberado_por', label: 'Liberada por', ro: true }]} /></>}
      <Anexos tipo="producao" refId={obra.id} obraId={obra.id} titulo="Levantamentos e cubações da produção (com fonte e versão)" podeAnexar={eh('diretor', 'engenheiro', 'controller')} podeRemover={eh('diretor')} />
    </>
  )
}

// produção do ano × físico planejado, por serviço e mês, com dias trabalhados, média diária e justificativa do desvio
// produção do mês por serviço e frente, com a eficiência: média por dia trabalhado ÷ produção por dia do planejamento
function ResumoMes({ obra, mes, n }) {
  const ini = mes + '-01'
  const { dados, erro } = useDados(async () => { const [ps, fis] = await Promise.all([todos(() => sb.from('producao').select('data, servico, frente, unidade, quantidade').eq('obra_id', obra.id).gte('data', ini).lte('data', fimDoMes(ini)).order('id')),
    sb.rpc('producao_fisico', { p_obra: obra.id, p_ano: Number(mes.slice(0, 4)) }).then((r) => r.data || [])]); return { ps, fis } }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.ps.length) return null
  const g = {}; for (const p of dados.ps) { const k = [p.servico, p.frente || '—', p.unidade].join('|'); const x = (g[k] ||= { servico: p.servico, frente: p.frente || '—', unidade: p.unidade, q: 0, dias: new Set() }); x.q += Number(p.quantidade); x.dias.add(p.data) }
  const plano = (x) => Number(dados.fis.find((f) => f.servico === x.servico && String(f.unidade).toLowerCase() === String(x.unidade).toLowerCase() && Number(f.producao_dia_plano) > 0)?.producao_dia_plano) || null
  const ls = Object.values(g).sort((a, b) => a.servico.localeCompare(b.servico) || a.frente.localeCompare(b.frente))
  return (<section className="bloco"><div className="bloco-topo"><h3>Produção de {mesBR(ini)} por serviço e frente</h3></div>
    <table><thead><tr><th>Serviço</th><th>Frente</th><th className="dir">Total do mês</th><th className="dir">Dias trabalhados</th><th className="dir">Média por dia</th><th className="dir">Plano por dia</th><th className="dir">Eficiência</th></tr></thead>
      <tbody>{ls.map((x, i) => { const m = x.q / x.dias.size, pl = plano(x), ef = pl ? m / pl * 100 : null
        return <tr key={i}><td>{x.servico}</td><td>{x.frente}</td><td className="dir"><b>{num(x.q)} {x.unidade}</b></td><td className="dir">{x.dias.size}</td><td className="dir">{num(m)}</td><td className="dir">{pl ? num(pl) : '—'}</td>
          <td className="dir">{ef == null ? '—' : <Selo tom={ef >= 100 ? 'ok' : ef >= 80 ? 'alerta' : 'ruim'}>{pct(ef)}</Selo>}</td></tr> })}</tbody></table>
    <p className="nota">Eficiência = produção real por dia trabalhado ÷ produção por dia do planejamento aprovado do ano. O plano é por serviço: quando o serviço tem mais de uma frente, cada frente é comparada com a meta do serviço inteiro.</p></section>)
}

function FisicoAno({ obra, ano, mes }) {
  const { eh } = useApp()
  const { dados, erro, recarregar } = useDados(async () => { const [f, j] = await Promise.all([q(sb.rpc('producao_fisico', { p_obra: obra.id, p_ano: ano })), q(sb.from('producao_justificativas').select('*').eq('obra_id', obra.id).gte('competencia', ano + '-01-01').lte('competencia', ano + '-12-01').order('em'))]); return { f, j } }, [obra.id, ano])
  if (erro) return <Erro msg={erro} />
  if (!dados || !dados.f.length) return null
  const chaves = [...new Set(dados.f.map((x) => x.servico + '|' + x.unidade))]
  const justificar = async (sv) => { const r = await perguntar('Justificar desvio de produção', [{ k: 't', label: `Por que a produção de ${sv} em ${MESES[mes - 1]}/${ano} ficou diferente do planejado`, type: 'textarea', req: true }], { ok: 'Registrar' })
    r && tentar(() => q(sb.from('producao_justificativas').insert({ obra_id: obra.id, competencia: `${ano}-${String(mes).padStart(2, '0')}-01`, servico: sv, texto: r.t })), recarregar) }
  return (<section className="bloco"><div className="bloco-topo"><h3>Produção de {ano} × físico planejado, por serviço e mês</h3></div>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th />{MESES.map((m) => <th key={m} className="dir">{m}</th>)}<th className="dir">Ano</th><th className="dir">Saldo do plano</th></tr></thead>
      <tbody>{chaves.flatMap((k) => { const [sv, un] = k.split('|'); const ls = dados.f.filter((x) => x.servico === sv && x.unidade === un); const de = (m) => ls.find((x) => x.mes === m) || {}
        const tp = soma(ls, (x) => x.previsto), tr = soma(ls, (x) => x.realizado), qp = Number(ls[0]?.qtd_plano) || tp; let ap = 0, ar = 0
        const js = dados.j.filter((j) => j.servico === sv)
        return [
          <tr key={k + 'p'} className="nivel1"><td rowSpan="5">{sv}<br /><small className="nota">{un}{ls[0]?.producao_dia_plano ? ` · plano ${num(ls[0].producao_dia_plano)}/dia` : ''}</small>
            {eh('engenheiro', 'diretor') && <><br /><button data-grava className="link" onClick={() => justificar(sv)}>Justificar {MESES[mes - 1]}</button></>}
            {js.map((j) => <div key={j.id}><small className="nota">{mesBR(j.competencia)}: {j.texto} · {j.por}</small></div>)}</td>
            <td>Previsto</td>{MESES.map((_, i) => <td key={i} className="dir">{Number(de(i + 1).previsto) ? num(de(i + 1).previsto) : ''}</td>)}<td className="dir">{num(tp)}</td><td className="dir">{num(qp - tr)}</td></tr>,
          <tr key={k + 'r'}><td>Realizado</td>{MESES.map((_, i) => { const d = de(i + 1); const r = Number(d.realizado) || 0, p = Number(d.previsto) || 0; return <td key={i} className={'dir ' + (r && p && r < p * 0.9 ? 'neg' : r && p && r >= p ? 'pos' : '')}>{r ? num(r) : ''}</td> })}<td className="dir"><b>{num(tr)}</b></td><td /></tr>,
          <tr key={k + 'd'}><td className="nota">Dias trabalhados</td>{MESES.map((_, i) => <td key={i} className="dir nota">{de(i + 1).dias || ''}</td>)}<td className="dir nota">{soma(ls, (x) => x.dias)}</td><td /></tr>,
          <tr key={k + 'm'}><td className="nota">Média por dia</td>{MESES.map((_, i) => { const d = de(i + 1); const m = d.dias ? d.realizado / d.dias : 0; return <td key={i} className={'dir nota ' + (m && Number(d.producao_dia_plano) && m < d.producao_dia_plano * 0.9 ? 'neg' : '')}>{m ? num(m) : ''}</td> })}<td className="dir nota">{soma(ls, (x) => x.dias) ? num(tr / soma(ls, (x) => x.dias)) : ''}</td><td /></tr>,
          <tr key={k + 'a'}><td className="nota">Avanço acumulado</td>{MESES.map((_, i) => { const d = de(i + 1); ap += Number(d.previsto) || 0; ar += Number(d.realizado) || 0; return <td key={i} className="dir nota">{qp && (ar || ap) ? `${pct(ar / qp * 100)} / ${pct(ap / qp * 100)}` : ''}</td> })}<td className="dir nota">{qp ? pct(tr / qp * 100) : ''}</td><td /></tr>] })}</tbody></table></div>
    <p className="nota">Previsto: físico mensal do planejamento aprovado (ou a quantidade do serviço pela distribuição do faturamento, quando o físico não foi informado). Média por dia em vermelho quando fica mais de 10% abaixo da produção diária do plano. Avanço acumulado: realizado / previsto, sobre a quantidade do plano.</p></section>)
}

// executado e ainda não medido: o que a obra já produziu e o cliente ainda não mediu, com o valor e o mês previsto de medição
function NaoMedido({ obra }) {
  const { dados } = useDados(() => sb.rpc('exec_nao_medido', { p_obra: obra.id }).then((r) => r.data || []), [obra.id])
  if (!dados || !dados.length) return null
  return (<section className="bloco"><div className="bloco-topo"><h3>Executado e não medido</h3></div>
    <table><thead><tr><th>Item</th><th>Serviço</th><th className="dir">Quantidade aguardando medição</th><th className="dir">Valor (preço do contrato)</th><th>Mês previsto de medição</th></tr></thead>
      <tbody>{dados.map((x) => <tr key={x.item_id}><td>{x.codigo} · {x.descricao}</td><td>{x.servico}</td><td className="dir">{num(x.quantidade, 4)} {x.unidade}</td><td className="dir">{brl(x.valor)}</td><td>{x.mes_previsto ? mesBR(x.mes_previsto) : <Selo tom="alerta">não informado</Selo>}</td></tr>)}
        <tr className="total"><td colSpan="3">Total</td><td className="dir">{brl(soma(dados, (x) => x.valor))}</td><td /></tr></tbody></table>
    <p className="nota">Produção lançada com item do contrato, menos o que já entrou em medição aprovada. O mês previsto é informado pelo engenheiro no lançamento da produção; na projeção, esse saldo entra só como faturamento.</p></section>)
}
