import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, num, brl, dataBR, mesBR, hojeISO, fimDoMes, soma, tentar, Selo, Carregando, avisar, confirmar, perguntar, MESES } from '../lib/util'
import { useApp } from '../App'
import { Anexos } from '../lib/Anexos'
import { FolgaAviso } from '../lib/FolgaAviso'
import { Checklists, Ocorrencias, Modelos } from './Checklist'
import Cartao from './Cartao'
import Abastecimentos from './Abastecimentos'
import MedLocacao from './MedLocacao'

// tipos mais comuns e o centro de custo da locação pelo tipo: veículos e comboio no indireto (CC0026), máquinas e caminhões de produção no direto (CC0033)
const TIPOS_EQ = ['Máquina', 'Caminhão basculante', 'Caminhão pipa', 'Caminhão espargidor', 'Caminhão prancha', 'Comboio', 'Veículo leve', 'Caminhonete', 'Ônibus / van', 'Usina', 'Rolo compactador', 'Vibroacabadora', 'Recicladora', 'Fresadora']
const ccDoTipo = (tipo) => { const t = String(tipo || '').toLowerCase(); if (!t.trim()) return null
  return /ve[ií]culo|caminhonete|pick-?up|carro|comboio|[oô]nibus|\bvan\b|moto|utilit/.test(t) ? 'CC0026' : 'CC0033' }

export default function Equipamentos() {
  const { obra, obras, eh, servicos, ccs, regra } = useApp()
  const pagaDisp = regra ? regra('equip_hora_paga_disposicao', true) !== false : true; const jornada = Number(regra ? regra('equip_jornada_h', 0) : 0) || 0
  const edita = eh('diretor', 'engenheiro', 'adm_equip')
  const [aba, setAba] = useState('chk'); const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0)
  const comp = mes + '-01'
  const { dados, erro, recarregar } = useDados(async () => {
    // período de medição da obra (dia de corte configurável), o mesmo usado para gerar o custo
    const per = await sb.rpc('equip_periodo', { p_obra: obra.id, p_comp: comp }).then((r) => { const x = Array.isArray(r.data) ? r.data[0] : r.data; return x?.ini ? x : { ini: comp, fim: fimDoMes(comp) } })
    const [tanques, eqs, ap, modelos, forn, ops, aloc, custos, frentes, fechados] = await Promise.all([sb.from('depositos').select('id, nome').eq('obra_id', obra.id).eq('ativo', true).not('insumo_id', 'is', null).order('nome').then((r) => r.data || []),
      q(sb.from('equipamentos').select('*').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo')),
      todos(() => sb.from('equip_apontamentos').select('*').eq('obra_id', obra.id).gte('data', per.ini).lte('data', per.fim).order('id')),
      q(sb.from('chk_modelos').select('id, nome').eq('ativo', true).order('nome')),
      q(sb.from('fornecedores').select('id, razao').order('razao')), sb.rpc('operadores_lista', { p_obra: obra.id }).then((r) => r.data || []),
      q(sb.from('equip_alocacoes').select('*').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('de', { ascending: false }).limit(1000)),
      q(sb.rpc('equip_custos', { p_obra: obra.id, p_ini: per.ini, p_fim: per.fim })), sb.from('equipes').select('nome').eq('obra_id', obra.id).eq('ativo', true).order('nome').then((r) => r.data || []),
      sb.from('lancamentos_custo').select('descricao, valor').eq('obra_id', obra.id).eq('origem', 'equipamento').eq('cancelado', false).eq('ref', `MED-EQ ${mes.slice(5, 7)}/${mes.slice(0, 4)}`).then((r) => r.data || []),
    ])
    const consPlano = await sb.rpc('equip_consumo_plano', { p_obra: obra.id, p_ano: Number(mes.slice(0, 4)) }).then((r) => r.data || [])
    return { eqs, ap, modelos, forn, ops, aloc, custos, frentes, tanques, consPlano, per, fechados }
  }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const optEq = dados.eqs.filter((e) => e.ativo).map((e) => ({ v: e.id, l: `${[e.codigo, e.placa].filter(Boolean).join(' · ')} · ${e.descricao}` }))
  const optServ = servicos.map((s) => ({ v: s.codigo, l: s.codigo }))
  // valor do dia conforme o contrato do equipamento: hora × horas, diária por dia pago, mensal ÷ dias do período, km × quilômetros
  const valorDia = (r) => { const e = dados.eqs.find((x) => x.id === r.equipamento_id); if (!e || !(e.valor > 0)) return '—';
    const prop = r.disposicao === 'proprietario' && !(r.horas_trab > 0); const nDia = dados.ap.filter((x) => x.equipamento_id === r.equipamento_id && x.data === r.data).length || 1
    const dPer = Math.round((new Date(dados.per.fim) - new Date(dados.per.ini)) / 864e5) + 1
    const v = e.valor_unidade === 'hora' ? r.horas_trab * e.valor : e.valor_unidade === 'km' ? (r.km ?? (r.medidor_fim != null && r.medidor_ini != null ? r.medidor_fim - r.medidor_ini : 0)) * e.valor : prop ? 0 : (e.valor_unidade === 'dia' ? e.valor : e.valor / dPer) / nDia
    return brl(v) }
  const resumo = dados.eqs.map((e) => { const a = dados.ap.filter((x) => x.equipamento_id === e.id); const h = soma(a, (x) => x.horas_trab), l = soma(a, (x) => x.litros), par = soma(a, (x) => x.horas_paradas)
    // mensal: proporcional aos dias de alocação na obra dentro do período, como no custo gerado
    const dia = (d) => Math.round(new Date(d + 'T12:00:00').getTime() / 864e5); const dPer = dia(dados.per.fim) - dia(dados.per.ini) + 1
    const dias = new Set(); for (const x of dados.aloc.filter((x) => x.equipamento_id === e.id && x.obra_id === obra.id && x.de <= dados.per.fim && (x.ate || dados.per.fim) >= dados.per.ini)) for (let d = dia(x.de > dados.per.ini ? x.de : dados.per.ini); d <= dia((x.ate || dados.per.fim) < dados.per.fim ? x.ate : dados.per.fim); d++) dias.add(d)   // dias distintos: o dia da troca de serviço não conta duas vezes
    const dAl = dias.size
    // por hora: trabalhadas + à disposição da obra, até a jornada (Regras), como na medição gerada; à disposição do proprietário não paga
    const pagas = !pagaDisp ? h : Object.values(a.reduce((m, x) => { m[x.data] = m[x.data] || { t: 0, d: 0 }; m[x.data].t += Number(x.horas_trab || 0); if (x.disposicao !== 'proprietario') m[x.data].d += Number(x.horas_disposicao || 0); return m }, {})).reduce((t, x) => t + (jornada > 0 ? Math.max(x.t, Math.min(jornada, x.t + x.d)) : x.t + x.d), 0)
    const fat = e.valor_unidade === 'hora' ? Math.max(pagas, e.garantia_horas) : e.valor_unidade === 'km' ? soma(a, (x) => Number(x.km ?? (x.medidor_fim != null && x.medidor_ini != null ? x.medidor_fim - x.medidor_ini : 0))) : e.valor_unidade === 'dia' ? new Set(a.filter((x) => !(x.disposicao === 'proprietario' && !(x.horas_trab > 0))).map((x) => x.data)).size : (dAl > 0 && dAl < dPer ? Math.round(dAl / dPer * 1e4) / 1e4 : 1)
    const fech = dados.fechados.filter((x) => String(x.descricao).startsWith(e.codigo + ' · ')); const fechado = fech.length ? soma(fech, (x) => x.valor) : null
    const km = soma(a, (x) => (x.medidor_fim != null && x.medidor_ini != null ? x.medidor_fim - x.medidor_ini : 0)); const odo = e.medidor === 'odometro'
    const c = dados.custos.find((x) => x.equipamento_id === e.id) || {}
    const lt = c.litros != null ? Number(c.litros) : l   // apontado + diesel comprado direto para o equipamento
    return { e, h, l: lt, par, odo, c, cons: odo ? (lt ? km / lt : null) : (h ? lt / h : null), valor: fat * e.valor, fechado } }).filter((r) => r.h || r.l || r.par || Number(r.c.custo_manutencao) || r.fechado != null)
  const desvio = Number(obra.consumo_desvio_pct ?? 10) / 100
  // consumo fora do padrão: gasta mais L/h, ou roda menos km/L, do que o cadastro (além do desvio aceito pela obra)
  const foraPadrao = (r) => r.cons != null && r.e.consumo_padrao && (r.odo ? r.cons < r.e.consumo_padrao * (1 - desvio) : r.cons > r.e.consumo_padrao * (1 + desvio))
  const porServico = Object.entries(dados.ap.reduce((m, x) => { const k = x.servico; m[k] = m[k] || { h: 0, p: 0, d: 0, l: 0 }; m[k].h += Number(x.horas_trab); m[k].p += Number(x.horas_paradas); m[k].d += Number(x.horas_disposicao || 0); m[k].l += Number(x.litros); return m }, {}))
  const porMotivo = Object.entries(dados.ap.filter((x) => Number(x.horas_paradas) > 0).reduce((m, x) => { const k = x.motivo_parada || 'Sem motivo informado'; m[k] = (m[k] || 0) + Number(x.horas_paradas); return m }, {})).sort((a, b) => b[1] - a[1])
  const fechar = async () => (await confirmar(`O custo de equipamentos de ${mesBR(mes)} será gerado a partir dos apontamentos. Uma medição anterior do mesmo mês é substituída.`, { titulo: 'Fechar medição de equipamentos', ok: 'Gerar custo' })) &&
    tentar(async () => { const k = await q(sb.rpc('equip_fechar_medicao', { p_obra: obra.id, p_comp: comp })); avisar(`${k} lançamento(s) de custo gerado(s) por equipamento e serviço.`, 'ok') }, recarregar)

  return (
    <>
      <div className="abas">{[['chk', 'Checklists'], ['apont', 'Apontamento diário'], ['abast', 'Abastecimentos'], ['oc', 'Ocorrências'], ['med', 'Medição e consumo do mês'], ['cartao', 'Cartão combustível'], ['frota', 'Cadastro de frota'], ['mod', 'Modelos de checklist']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {['apont', 'abast', 'med', 'cartao'].includes(aba) && <label className="linha">Mês <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} /></label>}
      {aba === 'chk' && <Checklists />}
      {aba === 'oc' && <Ocorrencias />}
      {aba === 'mod' && <Modelos />}
      {aba === 'abast' && <Abastecimentos mes={mes} eqs={dados.eqs} ops={dados.ops} edita={edita} aoMudar={() => setN(n + 1)} />}
      {aba === 'cartao' && <Cartao mes={mes} eqs={dados.eqs} edita={edita} />}
      {aba === 'apont' && <Crud key={mes} chave={mes} consulta={(c) => c.gte('data', comp).lte('data', fimDoMes(comp))} table="equip_apontamentos" titulo={'Horas e diesel de ' + mesBR(mes)} filter={{ obra_id: obra.id }} order="data" asc={false} podeEditar={edita} aoMudar={() => setN(n + 1)}
        antesSalvar={(r) => { const eqS = dados.eqs.find((e) => e.id === r.equipamento_id); r.horas_manutencao = r.horas_manutencao || 0
          if (r.horas_manutencao > 0 && !r.manut_descricao) throw new Error('Descreva a ocorrência da manutenção mecânica.')
          const semTrab = !(r.horas_trab > 0) && !(r.medidor_ini != null && r.medidor_fim != null && r.medidor_fim > r.medidor_ini) && !(r.litros > 0) && !(r.lubrificante_l > 0) && !(r.horas_manutencao > 0)
          if (semTrab && !r.disposicao && !r.motivo_parada) throw new Error('Dia sem trabalho: informe o motivo e se o equipamento ficou à disposição da obra ou do proprietário.')
          if (r.medidor_ini != null && r.medidor_fim != null && !r.horas_trab && dados.eqs.find((e) => e.id === r.equipamento_id)?.medidor !== 'odometro') r.horas_trab = r.medidor_fim - r.medidor_ini; r.horas_trab = r.horas_trab || 0; r.horas_paradas = r.horas_paradas || 0; if (r.horas_trab < 0 || r.horas_paradas < 0 || r.litros < 0) throw new Error('Horas e litros não podem ser negativos.'); if (r.horas_paradas > 0 && !r.motivo_parada) throw new Error('Informe o motivo da parada.'); r.horas_disposicao = r.horas_disposicao || 0; r.lubrificante_l = r.lubrificante_l || 0; r.litros = r.litros || 0; return r }} cols={[
          { k: 'data', label: 'Data', type: 'date', req: true, def: () => (hojeISO().slice(0, 7) === mes ? hojeISO() : comp) }, { k: 'equipamento_id', label: 'Equipamento', type: 'select', req: true, options: optEq, aoEscolher: (v) => { const e = dados.eqs.find((x) => x.id === v); return e ? { ...(e.operador_id ? { operador_id: e.operador_id } : {}), ...(e.servico ? { servico: e.servico } : {}) } : {} }, dica: 'Ao escolher, o operador habitual e o serviço atual do equipamento são sugeridos.' },
          { k: 'servico', label: 'Serviço', type: 'select', req: true, options: optServ },
          { k: 'frente', label: 'Frente', hide: true, lista: dados.frentes.map((f) => f.nome) }, { k: 'operador_id', label: 'Operador', type: 'select', hide: true, options: dados.ops.map((c) => ({ v: c.id, l: `${c.chapa || ''} ${c.nome}`.trim() })) },
          { k: 'medidor_ini', label: 'Horímetro/odômetro inicial', type: 'number', hide: true }, { k: 'medidor_fim', label: 'Horímetro/odômetro final', type: 'number', hide: true },
          { k: 'medidor_obs', label: 'Observação da leitura', hide: true, dica: 'Obrigatória quando a leitura é menor que a anterior ou o salto é fora do normal (ex.: medidor trocado).' },
          { k: 'horas_trab', label: 'Horas trabalhadas', type: 'number', dica: 'Em branco: final − inicial (horímetro).' }, { k: 'horas_paradas', label: 'Horas paradas', type: 'number' }, { k: 'horas_disposicao', label: 'Horas à disposição', type: 'number', def: 0, hide: true, dica: 'Equipamento pago por hora: as horas à disposição da obra são pagas junto com as trabalhadas, até a jornada diária (Regras).' },
          { k: 'motivo_parada', label: 'Motivo da parada ou do dia sem trabalho', type: 'select', options: ['Chuva', 'Manutenção', 'Falta de frente', 'Falta de operador', 'Folga', 'Outros'].map((v) => ({ v, l: v })) },
          { k: 'disposicao', label: 'Sem trabalho: à disposição', type: 'select', options: [{ v: 'obra', l: 'Da obra (ex.: chuva, falta de frente): é pago' }, { v: 'proprietario', l: 'Do proprietário (ex.: quebra, retirada): não é pago' }], fmt: (v) => (v === 'obra' ? 'da obra' : v === 'proprietario' ? <Selo tom="alerta">do proprietário</Selo> : '—'), dica: 'Dia do proprietário sem hora trabalhada não conta diária, sai do mensal proporcional e reduz a garantia de horas.' },
          { k: 'horas_manutencao', label: 'Horas de manutenção mecânica', type: 'number', def: 0, hide: true, dica: 'Entram no desconto por parada mecânica da medição. Não repita em horas paradas.' }, { k: 'manut_descricao', label: 'Ocorrência (o que quebrou e o que foi feito)', hide: true },
          { k: 'km', label: 'Km', ro: true, fmt: (v) => (v != null ? num(v) : '—') },
          { k: 'valor_dia', label: 'Valor do dia', ro: true, fmt: (_, r) => valorDia(r) },
          { k: 'litros', label: 'Diesel (L)', type: 'number' }, { k: 'lubrificante_l', label: 'Lubrificante (L)', type: 'number', def: 0, hide: true },
          { k: 'deposito_id', label: 'Diesel saiu do tanque', type: 'select', hide: true, options: dados.tanques.map((d) => ({ v: d.id, l: d.nome })), dica: 'Com o tanque informado, os litros baixam o estoque de diesel da obra. Em branco = posto ou cartão.' },
          { k: 'abast_origem', label: 'Abastecido por', type: 'select', hide: true, options: [['tanque', 'Tanque da obra'], ['comboio', 'Comboio'], ['cartao', 'Cartão combustível'], ['posto', 'Posto']].map(([v, l]) => ({ v, l })) },
          { k: 'medidor_abast', label: 'Medidor no abastecimento', type: 'number', hide: true }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true },
        ]} />}
      {aba === 'apont' && <Folgas obra={obra} edita={eh('diretor', 'engenheiro')} />}
      {aba === 'med' && <MedLocacao key={comp + n} comp={comp} mes={mes} />}
      {aba === 'med' && eh('diretor', 'engenheiro', 'controller') && <EquipPlano key={'ep' + comp + n} obra={obra} comp={comp} mes={mes} />}
      {aba === 'med' && <EquipServico obra={obra} ano={Number(mes.slice(0, 4))} eqs={dados.eqs} podePreco={eh('diretor')} />}
      {aba === 'med' && <section className="bloco">
        <div className="bloco-topo"><h3>Medição de {mesBR(mes)}: próprio e alugado geram custo</h3>{edita && <button data-grava onClick={fechar}>Fechar medição do mês → custo</button>}</div>
        <p className="nota">Período de medição: {dataBR(dados.per.ini)} a {dataBR(dados.per.fim)}. Depois de fechada a medição, a última coluna mostra o custo gerado; antes, uma prévia pela mesma regra (mensal proporcional aos dias na obra; diária por dia trabalhado, dividida entre os serviços do dia). Locação por hora paga o maior entre horas trabalhadas e garantia. Equipamento próprio é cobrado pelo aluguel interno. O custo vai para o CC do equipamento, no serviço apontado.</p>
        <table><thead><tr><th>Equipamento</th><th>Propriedade</th><th className="dir">Horas</th><th className="dir">Paradas</th><th className="dir">Disponib.</th><th className="dir">Diesel (L)</th><th className="dir">Consumo real</th><th className="dir">Padrão</th><th className="dir">Planejado</th><th className="dir">Diesel (R$)</th><th className="dir">Lubrif. (R$)</th><th className="dir">Manutenção (R$)</th><th className="dir">Valor unitário</th><th className="dir">Medição</th></tr></thead><tbody>
          {resumo.map((r) => { const { e, h, l, par, cons, valor, c, odo } = r; return <tr key={e.id}><td>{e.codigo} · {e.descricao}</td><td>{e.propriedade === 'proprio' ? 'Próprio' : 'Alugado'}</td>
            <td className="dir">{num(h)}</td><td className="dir">{num(par)}</td><td className="dir">{c.disponibilidade == null ? '—' : num(c.disponibilidade) + '%'}</td><td className="dir">{num(l)}</td>
            <td className="dir">{cons == null ? '—' : foraPadrao(r) ? <Selo tom="ruim">{num(cons)} {odo ? 'km/L' : 'L/h'}</Selo> : `${num(cons)} ${odo ? 'km/L' : 'L/h'}`}</td><td className="dir">{e.consumo_padrao ? `${num(e.consumo_padrao)} ${odo ? 'km/L' : 'L/h'}` : '—'}</td><td className="dir">{(() => { const pl = (dados.consPlano || []).find((x) => x.equipamento_id === e.id); return pl?.consumo_lh != null ? `${num(pl.consumo_lh)} L/h` : '—' })()}</td>
            <td className="dir">{c.custo_diesel ? brl(c.custo_diesel) : '—'}</td><td className="dir">{Number(c.custo_lubrificante) ? brl(c.custo_lubrificante) : Number(c.lubrificante) ? `${num(c.lubrificante)} L` : '—'}</td><td className="dir">{Number(c.custo_manutencao) ? brl(c.custo_manutencao) : '—'}</td>
            <td className="dir">{brl(e.valor)}/{e.valor_unidade}</td><td className="dir">{r.fechado != null ? <><b>{brl(r.fechado)}</b><br /><small className="nota">custo fechado</small></> : <>{brl(valor)}<br /><small className="nota">prévia</small></>}</td></tr> })}
          {!resumo.length && <tr><td colSpan="14" className="vazio">Sem apontamentos no mês.</td></tr>}
        </tbody></table>
        <p className="nota">Disponibilidade = (horas trabalhadas + à disposição) ÷ (trabalhadas + à disposição + paradas). Diesel em R$ = litros apontados × preço médio do litro nas compras de combustível dos últimos 90 dias{dados.custos[0]?.preco_litro ? ` (${brl(dados.custos[0].preco_litro)})` : ' (marque o insumo como combustível no cadastro)'}; manutenção = peças e serviços comprados para o equipamento no mês. São valores gerenciais: o custo já entrou pela compra. Em vermelho, consumo fora do padrão em mais de {num(desvio * 100)}%.</p>
        <div className="cartoes" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(320px, 1fr))' }}>
          <div><h4>Horas e diesel por serviço</h4><table><thead><tr><th>Serviço</th><th className="dir">Trabalhadas</th><th className="dir">À disposição</th><th className="dir">Paradas</th><th className="dir">Diesel (L)</th></tr></thead><tbody>
            {porServico.map(([s, v]) => <tr key={s}><td>{s}</td><td className="dir">{num(v.h)}</td><td className="dir">{num(v.d)}</td><td className="dir">{num(v.p)}</td><td className="dir">{num(v.l)}</td></tr>)}{!porServico.length && <tr><td colSpan="5" className="vazio">Sem apontamentos.</td></tr>}</tbody></table></div>
          <div><h4>Horas paradas por motivo</h4><table><thead><tr><th>Motivo</th><th className="dir">Horas</th></tr></thead><tbody>
            {porMotivo.map(([m, h]) => <tr key={m}><td>{m}</td><td className="dir">{num(h)}</td></tr>)}{!porMotivo.length && <tr><td colSpan="2" className="vazio">Nenhuma parada no mês.</td></tr>}</tbody></table></div>
        </div>
      </section>}
      {aba === 'frota' && <SaidasPendentes obra={obra} n={n} />}
      {aba === 'frota' && <Crud table="equipamentos" importavel titulo="Frota" order="codigo" podeEditar={edita} podeExcluir={false} aoMudar={() => setN(n + 1)} defaults={{}}
        acoes={(e) => edita && <button data-grava className="link" onClick={async () => { const r = await perguntar(`Movimentar ${e.codigo}`, [
          { k: 'obra', label: 'Destino', req: true, options: [{ v: 'patio', l: 'Sair da obra (pátio / devolução)' }, ...obras.filter((o) => o.id !== e.obra_id).map((o) => ({ v: o.id, l: `${o.codigo} · ${o.nome}` }))] },
          { k: 'data', label: 'Data da movimentação', type: 'date', req: true, def: hojeISO() }, { k: 'medidor', label: 'Horímetro ou odômetro na saída', type: 'number', req: true }, { k: 'obs', label: 'Observação' }],
          { msg: 'A obra, a data e o medidor ficam no histórico do equipamento.', ok: 'Movimentar' }); if (!r) return
          tentar(() => q(sb.rpc('equip_mover', { p_equip: e.id, p_obra: r.obra === 'patio' ? null : r.obra, p_servico: null, p_medidor: Number(r.medidor), p_data: r.data, p_obs: r.obs || null })), () => setN((x) => x + 1), 'Equipamento movimentado.') }}>Movimentar</button>} cols={[
        { k: 'situacao', label: 'Situação', type: 'select', req: true, def: 'rodando', options: [{ v: 'rodando', l: 'Rodando' }, { v: 'a_disposicao', l: 'À disposição' }, { v: 'parado', l: 'Parado' }, { v: 'manutencao', l: 'Em manutenção' }] },
        { k: 'codigo', label: 'Código de frota', req: true }, { k: 'placa', label: 'Placa', hide: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'tipo', label: 'Tipo', hide: true, lista: TIPOS_EQ, dica: 'Veículo leve, caminhão de apoio e comboio vão para o centro de custo de veículos (indireto); máquinas e caminhões de produção, para o de máquinas e equipamentos (direto).' }, { k: 'modelo', label: 'Fabricante e modelo', hide: true },
        { k: 'operador_id', label: 'Operador habitual', type: 'select', hide: true, options: dados.ops.map((c) => ({ v: c.id, l: `${c.chapa || ''} ${c.nome}`.trim() })) },
        { k: 'modelo_id', label: 'Modelo de checklist', type: 'select', req: true, options: dados.modelos.map((m) => ({ v: m.id, l: m.nome })), fmt: (v) => dados.modelos.find((m) => m.id === v)?.nome || <Selo tom="ruim">definir</Selo> },
        { k: 'propriedade', label: 'Propriedade', type: 'select', req: true, def: 'proprio', options: [{ v: 'proprio', l: 'Próprio' }, { v: 'alugado', l: 'Alugado' }] },
        { k: 'locador_id', label: 'Locador (fornecedor)', type: 'select', hide: true, options: dados.forn.map((f) => ({ v: f.id, l: f.razao })) }, { k: 'locador', label: 'Locador (texto livre)', hide: true },
        { k: 'data_entrada', label: 'Entrada na empresa ou na obra', type: 'date', hide: true, dica: 'Não aceita lançamento antes desta data.' }, { k: 'data_saida', label: 'Saída (devolução ou baixa)', type: 'date', hide: true, dica: 'Não aceita lançamento depois desta data.' },
        { k: 'contrato_numero', label: 'Locação: nº do contrato', hide: true },
        { k: 'locacao_ini', label: 'Locação: início da vigência', type: 'date', hide: true }, { k: 'locacao_fim', label: 'Locação: fim da vigência', type: 'date', hide: true },
        { k: 'email_dono', label: 'E-mail(s) do dono / locador', hide: true, dica: 'Recebe o link de validação dos checklists de entrada e de saída. Vários e-mails: separe por vírgula.' },
        { k: 'valor', label: 'Valor de aluguel', type: 'money', req: true, def: 0, dica: 'Para equipamento próprio é o aluguel interno, definido só pelo diretor.' },
        { k: 'valor_unidade', label: 'Por', type: 'select', req: true, def: 'hora', options: [['hora', 'hora'], ['dia', 'dia'], ['mes', 'mês'], ['km', 'km rodado']].map(([v, l]) => ({ v, l })) },
        { k: 'valor_aquisicao', label: 'Valor de aquisição (próprio)', type: 'money', hide: true, dica: 'Com a data e a vida útil, gera a depreciação mensal na contabilidade.' }, { k: 'data_aquisicao', label: 'Data de aquisição', type: 'date', hide: true },
        { k: 'vida_util_meses', label: 'Vida útil (meses)', type: 'number', hide: true }, { k: 'valor_residual', label: 'Valor residual', type: 'money', hide: true, def: 0 },
        { k: 'garantia_horas', label: 'Garantia mínima (h/mês)', type: 'number', def: 0 }, { k: 'parada_franquia_h', label: 'Parada mecânica: franquia no mês (h)', type: 'number', hide: true, dica: 'Regra do contrato de locação. Preenchida, a medição já sugere o desconto pelas horas paradas além da franquia. Em branco: desconto digitado na medição.' }, { k: 'parada_desconto_pct', label: 'Parada mecânica: desconto por hora (% do valor da hora)', type: 'number', hide: true, dica: 'Em branco = 100%. Locação por dia usa 8 h por dia; mensal, 220 h por mês.' },
        { k: 'tanque_l', label: 'Capacidade do tanque (L)', type: 'number', hide: true, dica: 'Usada no acerto de diesel com o locador: diferença de tanque entre a entrada e a saída.' }, { k: 'consumo_padrao', label: 'Consumo padrão (L/h ou km/L)', type: 'number', dica: 'L/h para horímetro; km/L para odômetro.' },
        { k: 'medidor', label: 'Medidor', type: 'select', def: 'horimetro', req: true, hide: true, options: [{ v: 'horimetro', l: 'Horímetro' }, { v: 'odometro', l: 'Odômetro' }] },
        { k: 'obra_id', label: 'Obra atual', type: 'select', def: obra.id, options: obras.map((o) => ({ v: o.id, l: o.codigo })), fmt: (v) => obras.find((o) => o.id === v)?.codigo || 'Sem obra', dica: 'A troca de obra ou de serviço fica no histórico do equipamento.' },
        { k: 'servico', label: 'Serviço atual', type: 'select', options: optServ, hide: true },
        { k: 'cc', label: 'CC do custo', type: 'select', req: true, def: 'CC0033', hide: true, options: ccs.filter((c) => ['CC0033', 'CC0026'].includes(c.codigo)).map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })),
          // a locação vai para o CC de máquinas (direto) ou de veículos e comboio (indireto), conforme o tipo do equipamento
          dicaDe: (ed, setEd) => { const alvo = ccDoTipo(ed.tipo); return alvo && ccs.some((c) => c.codigo === alvo) && ed.cc !== alvo ? <small>Pelo tipo “{ed.tipo}”, o centro de custo indicado é {alvo} · {ccs.find((c) => c.codigo === alvo)?.nome}. <button data-grava type="button" className="link" onClick={() => setEd({ ...ed, cc: alvo })}>Usar {alvo}</button></small> : null } },
        { k: 'cubagem_m3', label: 'Caminhão: volume da caçamba (m³)', type: 'number', hide: true, dica: 'A cubagem medida, com data, fica em Cadastros › Fornecedores › Cubagem dos caminhões.' },
        { k: 'ativo', label: 'Ativo', type: 'bool', def: true, dica: 'Desativado não aceita novos apontamentos nem produção.' },
      ]} />}
      {aba === 'frota' && <ContratosLocacao eqs={dados.eqs} obra={obra} edita={edita} />}
      {aba === 'frota' && <section className="bloco"><div className="bloco-topo"><h3>Histórico de obra e serviço dos equipamentos</h3></div>
        <div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Equipamento</th><th>Obra</th><th>Serviço</th><th>De</th><th>Até</th><th className="dir">Medidor</th><th>Observação</th><th>Registrado por</th></tr></thead>
          <tbody>{dados.aloc.map((a) => { const e = dados.eqs.find((x) => x.id === a.equipamento_id); if (!e) return null
            return <tr key={a.id}><td>{e.codigo} · {e.descricao}</td><td>{obras.find((o) => o.id === a.obra_id)?.codigo || '—'}</td><td>{a.servico || '—'}</td><td>{a.de.split('-').reverse().join('/')}</td><td>{a.ate ? a.ate.split('-').reverse().join('/') : <Selo tom="ok">atual</Selo>}</td><td className="dir">{a.medidor != null ? num(a.medidor) : '—'}</td><td>{a.obs || '—'}</td><td>{a.por || '—'}</td></tr> })}
            {!dados.aloc.length && <tr><td colSpan="8" className="vazio">Sem movimentações registradas.</td></tr>}</tbody></table></div>
        <p className="nota">Gerado sozinho quando a obra ou o serviço do equipamento muda no cadastro.</p></section>}
    </>
  )
}

// custo de equipamentos por serviço: planejado × ajustado pela produção × realizado, separando o efeito da produção do desvio de custo
// horas, paradas, diesel, lubrificante e manutenção por equipamento, serviço e mês do ano
function EquipServico({ obra, ano, eqs, podePreco }) {
  const { recarregarApp } = useApp()
  const { dados, erro } = useDados(() => todos(() => sb.rpc('equip_custos_servico', { p_obra: obra.id, p_ini: `${ano}-01-01`, p_fim: `${ano}-12-31` }).order('equipamento_id').order('mes').order('servico')), [obra.id, ano, obra.lubrificante_preco])
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const nome = (id) => { const e = eqs.find((x) => x.id === id); return e ? `${e.codigo} · ${e.descricao}` : '—' }
  const preco = async () => { const r = await perguntar('Preço do lubrificante', [{ k: 'p', label: 'Preço por litro (R$)', type: 'number', req: true, def: obra.lubrificante_preco ?? '' }], { msg: 'Usado para valorizar o lubrificante apontado nos equipamentos desta obra.', ok: 'Gravar' })
    r && tentar(() => q(sb.from('obras').update({ lubrificante_preco: Number(r.p) || null }).eq('id', obra.id)), () => recarregarApp && recarregarApp(), 'Preço gravado.') }
  return (<section className="bloco"><div className="bloco-topo"><h3>Equipamentos por serviço e mês em {ano}</h3>{podePreco && <button data-grava className="sec" onClick={preco}>Preço do lubrificante{obra.lubrificante_preco ? `: ${brl(obra.lubrificante_preco)}/L` : ''}</button>}</div>
    <div className="rolagem" style={{ maxHeight: 420 }}><table><thead><tr><th>Equipamento</th><th>Mês</th><th>Serviço</th><th className="dir">Horas</th><th className="dir">Paradas</th><th>Motivos de parada</th><th className="dir">Diesel (L)</th><th className="dir">Diesel (R$)</th><th className="dir">Lubrif. (L)</th><th className="dir">Lubrif. (R$)</th><th className="dir">Manutenção (R$)</th></tr></thead>
      <tbody>{dados.map((r, i) => <tr key={i}><td>{nome(r.equipamento_id)}</td><td>{MESES[r.mes - 1]}</td><td>{r.servico}</td><td className="dir">{num(r.horas)}</td><td className="dir">{Number(r.paradas) ? num(r.paradas) : ''}</td><td>{r.motivos || ''}</td>
        <td className="dir">{Number(r.litros) ? num(r.litros) : ''}</td><td className="dir">{Number(r.custo_diesel) ? brl(r.custo_diesel) : ''}</td><td className="dir">{Number(r.lubrificante) ? num(r.lubrificante) : ''}</td><td className="dir">{Number(r.custo_lubrificante) ? brl(r.custo_lubrificante) : ''}</td><td className="dir">{Number(r.custo_manutencao) ? brl(r.custo_manutencao) : ''}</td></tr>)}
        {!dados.length && <tr><td colSpan="11" className="vazio">Sem apontamentos nem compras para equipamentos em {ano}.</td></tr>}
        {dados.length > 0 && <tr className="total"><td colSpan="3">Total</td><td className="dir">{num(soma(dados, (r) => r.horas))}</td><td className="dir">{num(soma(dados, (r) => r.paradas))}</td><td /><td className="dir">{num(soma(dados, (r) => r.litros))}</td><td className="dir">{brl(soma(dados, (r) => r.custo_diesel))}</td><td className="dir">{num(soma(dados, (r) => r.lubrificante))}</td><td className="dir">{brl(soma(dados, (r) => r.custo_lubrificante || 0))}</td><td className="dir">{brl(soma(dados, (r) => r.custo_manutencao))}</td></tr>}</tbody></table></div>
  </section>)
}

function EquipPlano({ obra, comp, mes }) {
  const { dados, erro } = useDados(() => q(sb.rpc('equip_plan_real', { p_obra: obra.id, p_comp: comp })), [obra.id, comp])
  if (erro) return <Erro msg={erro} />
  if (!dados) return null
  const cor = (v) => 'dir ' + (v > 0.005 ? 'neg' : v < -0.005 ? 'pos' : '')
  return (<section className="bloco"><div className="bloco-topo"><h3>Equipamentos por serviço em {mesBR(mes)}: planejado × realizado</h3></div>
    <div className="rolagem"><table><thead><tr><th>Serviço</th><th className="dir">Planejado (30 dias)</th><th className="dir">Ajustado pela produção</th><th className="dir">Realizado</th><th className="dir">Medido (locação aprovada)</th><th className="dir">Efeito da produção</th><th className="dir">Desvio de custo</th><th className="dir">· efeito do preço</th><th className="dir">· efeito das horas</th>
      <th className="dir">Diesel e lubrificante</th><th className="dir">Manutenção</th><th className="dir">Horas previstas</th><th className="dir">Horas apontadas</th><th className="dir">R$/h previsto</th><th className="dir">R$/h realizado</th></tr></thead>
      <tbody>{dados.map((r) => <tr key={r.servico}><td>{r.servico}</td><td className="dir">{brl(r.planejado)}</td><td className="dir">{brl(r.ajustado)}</td><td className="dir"><b>{brl(r.realizado)}</b></td><td className="dir">{Number(r.medido) ? brl(r.medido) : '—'}</td>
        <td className={cor(r.efeito_producao)}>{brl(r.efeito_producao)}</td><td className={cor(r.desvio)}><b>{brl(r.desvio)}</b></td><td className={cor(r.efeito_preco)}>{r.efeito_preco == null ? '—' : brl(r.efeito_preco)}</td><td className={cor(r.efeito_horas)}>{r.efeito_horas == null ? '—' : brl(r.efeito_horas)}</td>
        <td className="dir">{Number(r.diesel) ? brl(r.diesel) : '—'}</td><td className="dir">{Number(r.manutencao) ? brl(r.manutencao) : '—'}</td><td className="dir">{num(r.horas_plan, 1)}</td><td className="dir">{num(r.horas_real, 1)}</td>
        <td className="dir">{r.custo_hora_plan == null ? '—' : brl(r.custo_hora_plan)}</td><td className="dir">{r.custo_hora_real == null ? '—' : brl(r.custo_hora_real)}</td></tr>)}
        {!dados.length && <tr><td colSpan="15" className="vazio">Sem equipamento planejado nem custo de equipamento neste mês.</td></tr>}
        {dados.length > 1 && <tr className="total"><td>Total</td>{['planejado', 'ajustado', 'realizado', 'medido', 'efeito_producao', 'desvio', 'efeito_preco', 'efeito_horas', 'diesel', 'manutencao'].map((k) => <td key={k} className="dir">{brl(soma(dados, (r) => r[k] || 0))}</td>)}<td className="dir">{num(soma(dados, (r) => r.horas_plan), 1)}</td><td className="dir">{num(soma(dados, (r) => r.horas_real), 1)}</td><td colSpan="2" /></tr>}</tbody></table></div>
    <p className="nota">Planejado: custo de equipamentos do planejamento aprovado para um mês cheio. Ajustado: o mesmo custo na proporção da produção feita no mês. Efeito da produção = ajustado − planejado (produziu menos ou mais que o previsto). Desvio de custo = realizado − ajustado, dividido em efeito do preço (R$/h diferente do plano, nas horas apontadas) e efeito das horas (horas a mais ou a menos que o plano ajustado, ao preço do plano). Medido: valor final das medições de locação aprovadas no mês, pelo serviço do equipamento. Diesel, lubrificante e manutenção são gerenciais (litros × preço; peças compradas para o equipamento). O realizado é o custo gerado em “Fechar medição do mês”.</p>
  </section>)
}

// checklist de saída finalizado sem a movimentação: o equipamento continua alocado na obra até alguém usar "Movimentar"
function SaidasPendentes({ obra, n }) {
  const { dados } = useDados(() => sb.rpc('equip_saidas_pendentes', { p_obra: obra.id }).then((r) => r.data || [], () => []), [obra.id, n])
  if (!dados?.length) return null
  return <p className="aviso">Checklist de saída finalizado e equipamento ainda alocado nesta obra: {dados.map((d) => `${d.codigo} (saída em ${dataBR(d.saida)}, leitura ${num(d.medidor)})`).join('; ')}. Use “Movimentar” na linha do equipamento para registrar a saída; enquanto isso ele continua contando como da obra.</p>
}

// documento do contrato de locação de cada equipamento alugado da obra
function ContratosLocacao({ eqs, obra, edita }) {
  const alug = (eqs || []).filter((e) => e.propriedade === 'alugado' && e.obra_id === obra.id)
  const [id, setId] = useState('')
  const e = alug.find((x) => x.id === id)
  if (!alug.length) return null
  return <><section className="bloco"><div className="bloco-topo"><h3>Contratos de locação</h3>
    <select value={id} onChange={(x) => setId(x.target.value)} aria-label="Equipamento alugado"><option value="">Escolha o equipamento alugado…</option>{alug.map((x) => <option key={x.id} value={x.id}>{x.codigo} · {x.descricao}</option>)}</select></div>
    {e ? <p className="nota">{e.contrato_numero ? 'Contrato nº ' + e.contrato_numero : 'Sem número de contrato'} · {e.valor_unidade === 'mes' ? 'pagamento mensal' : e.valor_unidade === 'dia' ? 'pagamento por diária' : e.valor_unidade === 'km' ? 'pagamento por km rodado' : 'pagamento por hora'}{e.locacao_ini ? ' · vigência de ' + e.locacao_ini.split('-').reverse().join('/') + (e.locacao_fim ? ' a ' + e.locacao_fim.split('-').reverse().join('/') : '') : ''}. Número, valor e vigência são alterados no cadastro do equipamento.</p>
      : <p className="nota">Escolha um equipamento alugado para ver e anexar o documento do contrato.</p>}</section>
    {e && <Anexos tipo="equip_contrato" refId={e.id} obraId={obra.id} titulo={'Documentos do contrato de ' + e.codigo} podeAnexar={edita} podeRemover={false} sugestao="Contrato de locação assinado" />}</>
}

// Folga de pagamento da obra: um lançamento por período, sem apontamento dia a dia
function Folgas({ obra, edita }) {
  const [n, setN] = useState(0)
  return <><FolgaAviso obra={obra} n={n} />
    <Crud table="obra_folgas" importavel={false} titulo={'Folgas de pagamento de ' + obra.codigo} filter={{ obra_id: obra.id }} defaults={{ obra_id: obra.id }} order="ini" asc={false} podeEditar={edita} aoMudar={() => setN((x) => x + 1)} vazio="Nenhuma folga lançada."
      cols={[{ k: 'ini', label: 'Primeiro dia', type: 'date', req: true }, { k: 'fim', label: 'Último dia', type: 'date', req: true }, { k: 'descricao', label: 'Descrição' },
        { k: 'efeito', label: 'Equipamentos no período', type: 'select', req: true, def: 'obra', options: [{ v: 'obra', l: 'À disposição da obra: são pagos' }, { v: 'proprietario', l: 'À disposição do proprietário: não são pagos' }], fmt: (v) => (v === 'obra' ? 'à disposição da obra (pagos)' : 'à disposição do proprietário (não pagos)') },
        { k: 'por', label: 'Lançada por', ro: true }]} />
    <p className="nota">Na folga não é preciso apontar cada equipamento dia a dia. À disposição da obra: cada dia conta como diária e o mensal é pago inteiro. À disposição do proprietário: os dias saem da diária, do mensal proporcional e da garantia de horas. Um apontamento feito num dia da folga vale sobre a regra do período. O número de dias do ciclo e a antecedência do alerta ficam em Regras da empresa.</p></>
}
