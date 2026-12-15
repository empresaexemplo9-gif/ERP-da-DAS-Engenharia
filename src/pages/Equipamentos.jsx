import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, num, brl, hojeISO, fimDoMes, soma, tentar, Selo, Carregando, avisar, confirmar } from '../lib/util'
import { useApp } from '../App'
import { Checklists, Ocorrencias, Modelos } from './Checklist'
import Cartao from './Cartao'

export default function Equipamentos() {
  const { obra, obras, eh, servicos, ccs } = useApp()
  const edita = eh('diretor', 'engenheiro', 'adm_equip')
  const [aba, setAba] = useState('chk'); const [mes, setMes] = useState(hojeISO().slice(0, 7)); const [n, setN] = useState(0)
  const comp = mes + '-01'
  const { dados, erro, recarregar } = useDados(async () => {
    const [eqs, ap, modelos, forn, ops, aloc] = await Promise.all([
      q(sb.from('equipamentos').select('*').or(`obra_id.eq.${obra.id},obra_id.is.null`).order('codigo')),
      q(sb.from('equip_apontamentos').select('*').eq('obra_id', obra.id).gte('data', comp).lte('data', fimDoMes(comp))),
      q(sb.from('chk_modelos').select('id, nome').eq('ativo', true).order('nome')),
      q(sb.from('fornecedores').select('id, razao').order('razao')), sb.from('colaboradores').select('id, nome, chapa').eq('obra_id', obra.id).eq('situacao', 'ativo').order('nome').then((r) => r.data || []),
      q(sb.from('equip_alocacoes').select('*').order('de', { ascending: false }).limit(400)),
    ])
    return { eqs, ap, modelos, forn, ops, aloc }
  }, [obra.id, mes, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const optEq = dados.eqs.filter((e) => e.ativo).map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` }))
  const optServ = servicos.map((s) => ({ v: s.codigo, l: s.codigo }))
  const resumo = dados.eqs.map((e) => { const a = dados.ap.filter((x) => x.equipamento_id === e.id); const h = soma(a, (x) => x.horas_trab), l = soma(a, (x) => x.litros), par = soma(a, (x) => x.horas_paradas)
    const fat = e.valor_unidade === 'hora' ? Math.max(h, e.garantia_horas) : e.valor_unidade === 'dia' ? new Set(a.map((x) => x.data)).size : (h > 0 ? 1 : 0)
    return { e, h, l, par, cons: h ? l / h : null, valor: a.length ? fat * e.valor : 0 } }).filter((r) => r.h || r.l || r.par)
  const fechar = async () => (await confirmar(`O custo de equipamentos de ${mes} será gerado a partir dos apontamentos. Uma medição anterior do mesmo mês é substituída.`, { titulo: 'Fechar medição de equipamentos', ok: 'Gerar custo' })) &&
    tentar(async () => { const k = await q(sb.rpc('equip_fechar_medicao', { p_obra: obra.id, p_comp: comp })); avisar(`${k} lançamento(s) de custo gerado(s) por equipamento e serviço.`, 'ok') }, recarregar)

  return (
    <>
      <div className="abas">{[['chk', 'Checklists'], ['apont', 'Apontamento diário'], ['oc', 'Ocorrências'], ['med', 'Medição e consumo do mês'], ['cartao', 'Cartão combustível'], ['frota', 'Cadastro de frota'], ['mod', 'Modelos de checklist']].map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {['apont', 'med', 'cartao'].includes(aba) && <label className="linha">Mês <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} /></label>}
      {aba === 'chk' && <Checklists />}
      {aba === 'oc' && <Ocorrencias />}
      {aba === 'mod' && <Modelos />}
      {aba === 'cartao' && <Cartao mes={mes} eqs={dados.eqs} edita={edita} />}
      {aba === 'apont' && <Crud key={mes} chave={mes} consulta={(c) => c.gte('data', comp).lte('data', fimDoMes(comp))} table="equip_apontamentos" titulo={'Horas e diesel de ' + mes} filter={{ obra_id: obra.id }} order="data" asc={false} podeEditar={edita} aoMudar={() => setN(n + 1)}
        antesSalvar={(r) => { if (r.medidor_ini != null && r.medidor_fim != null && !r.horas_trab) r.horas_trab = r.medidor_fim - r.medidor_ini; r.horas_trab = r.horas_trab || 0; r.horas_paradas = r.horas_paradas || 0; r.litros = r.litros || 0; return r }} cols={[
          { k: 'data', label: 'Data', type: 'date', req: true, def: () => (hojeISO().slice(0, 7) === mes ? hojeISO() : comp) }, { k: 'equipamento_id', label: 'Equipamento', type: 'select', req: true, options: optEq },
          { k: 'servico', label: 'Serviço', type: 'select', req: true, options: optServ },
          { k: 'medidor_ini', label: 'Horímetro/odômetro inicial', type: 'number', hide: true }, { k: 'medidor_fim', label: 'Horímetro/odômetro final', type: 'number', hide: true },
          { k: 'horas_trab', label: 'Horas trabalhadas', type: 'number', dica: 'Em branco: final − inicial.' }, { k: 'horas_paradas', label: 'Horas paradas', type: 'number' },
          { k: 'motivo_parada', label: 'Motivo da parada', type: 'select', options: ['Chuva', 'Manutenção', 'Falta de frente', 'Falta de operador', 'Outros'].map((v) => ({ v, l: v })) },
          { k: 'litros', label: 'Diesel (L)', type: 'number' }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true },
        ]} />}
      {aba === 'med' && <section className="bloco">
        <div className="bloco-topo"><h3>Medição de {mes}: próprio e alugado geram custo</h3>{edita && <button onClick={fechar}>Fechar medição do mês → custo</button>}</div>
        <p className="nota">Locação por hora paga o maior entre horas trabalhadas e garantia. Equipamento próprio é cobrado pelo aluguel interno. O custo vai para o CC do equipamento, no serviço apontado.</p>
        <table><thead><tr><th>Equipamento</th><th>Propriedade</th><th className="dir">Horas</th><th className="dir">Paradas</th><th className="dir">Diesel (L)</th><th className="dir">L/h real</th><th className="dir">L/h padrão</th><th className="dir">Valor unitário</th><th className="dir">Medição prevista</th></tr></thead><tbody>
          {resumo.map(({ e, h, l, par, cons, valor }) => <tr key={e.id}><td>{e.codigo} · {e.descricao}</td><td>{e.propriedade === 'proprio' ? 'Próprio' : 'Alugado'}</td>
            <td className="dir">{num(h)}</td><td className="dir">{num(par)}</td><td className="dir">{num(l)}</td>
            <td className="dir">{cons != null && e.consumo_padrao && cons > e.consumo_padrao * 1.1 ? <Selo tom="ruim">{num(cons)}</Selo> : num(cons)}</td><td className="dir">{num(e.consumo_padrao)}</td>
            <td className="dir">{brl(e.valor)}/{e.valor_unidade}</td><td className="dir">{brl(valor)}</td></tr>)}
          {!resumo.length && <tr><td colSpan="9" className="vazio">Sem apontamentos no mês.</td></tr>}
        </tbody></table>
      </section>}
      {aba === 'frota' && <Crud table="equipamentos" titulo="Frota" order="codigo" podeEditar={edita} podeExcluir={false} aoMudar={() => setN(n + 1)} defaults={{}} cols={[
        { k: 'codigo', label: 'Código de frota', req: true }, { k: 'placa', label: 'Placa', hide: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'tipo', label: 'Tipo', hide: true }, { k: 'modelo', label: 'Fabricante e modelo', hide: true },
        { k: 'operador_id', label: 'Operador habitual', type: 'select', hide: true, options: dados.ops.map((c) => ({ v: c.id, l: `${c.chapa || ''} ${c.nome}`.trim() })) },
        { k: 'modelo_id', label: 'Modelo de checklist', type: 'select', req: true, options: dados.modelos.map((m) => ({ v: m.id, l: m.nome })), fmt: (v) => dados.modelos.find((m) => m.id === v)?.nome || <Selo tom="ruim">definir</Selo> },
        { k: 'propriedade', label: 'Propriedade', type: 'select', req: true, def: 'proprio', options: [{ v: 'proprio', l: 'Próprio' }, { v: 'alugado', l: 'Alugado' }] },
        { k: 'locador_id', label: 'Locador (fornecedor)', type: 'select', hide: true, options: dados.forn.map((f) => ({ v: f.id, l: f.razao })) }, { k: 'locador', label: 'Locador (texto livre)', hide: true },
        { k: 'locacao_ini', label: 'Locação: início da vigência', type: 'date', hide: true }, { k: 'locacao_fim', label: 'Locação: fim da vigência', type: 'date', hide: true },
        { k: 'email_dono', label: 'E-mail(s) do dono / locador', hide: true, dica: 'Recebe o link de validação dos checklists de entrada e de saída. Vários e-mails: separe por vírgula.' },
        { k: 'valor', label: 'Valor de aluguel', type: 'money', req: true, def: 0 },
        { k: 'valor_unidade', label: 'Por', type: 'select', req: true, def: 'hora', options: ['hora', 'dia', 'mes'].map((v) => ({ v, l: v })) },
        { k: 'garantia_horas', label: 'Garantia mínima (h/mês)', type: 'number', def: 0 }, { k: 'consumo_padrao', label: 'Consumo padrão (L/h ou km/L)', type: 'number', dica: 'L/h para horímetro; km/L para odômetro.' },
        { k: 'medidor', label: 'Medidor', type: 'select', def: 'horimetro', req: true, hide: true, options: [{ v: 'horimetro', l: 'Horímetro' }, { v: 'odometro', l: 'Odômetro' }] },
        { k: 'obra_id', label: 'Obra atual', type: 'select', def: obra.id, options: obras.map((o) => ({ v: o.id, l: o.codigo })), fmt: (v) => obras.find((o) => o.id === v)?.codigo || 'Sem obra', dica: 'A troca de obra ou de serviço fica no histórico do equipamento.' },
        { k: 'servico', label: 'Serviço atual', type: 'select', options: optServ, hide: true },
        { k: 'cc', label: 'CC do custo', type: 'select', req: true, def: 'CC0033', hide: true, options: ccs.filter((c) => ['CC0033', 'CC0026'].includes(c.codigo)).map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })) },
        { k: 'ativo', label: 'Ativo', type: 'bool', def: true },
      ]} />}
      {aba === 'frota' && <section className="bloco"><div className="bloco-topo"><h3>Histórico de obra e serviço dos equipamentos</h3></div>
        <div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Equipamento</th><th>Obra</th><th>Serviço</th><th>De</th><th>Até</th><th>Registrado por</th></tr></thead>
          <tbody>{dados.aloc.map((a) => { const e = dados.eqs.find((x) => x.id === a.equipamento_id); if (!e) return null
            return <tr key={a.id}><td>{e.codigo} · {e.descricao}</td><td>{obras.find((o) => o.id === a.obra_id)?.codigo || '—'}</td><td>{a.servico || '—'}</td><td>{a.de.split('-').reverse().join('/')}</td><td>{a.ate ? a.ate.split('-').reverse().join('/') : <Selo tom="ok">atual</Selo>}</td><td>{a.por || '—'}</td></tr> })}
            {!dados.aloc.length && <tr><td colSpan="6" className="vazio">Sem movimentações registradas.</td></tr>}</tbody></table></div>
        <p className="nota">Gerado sozinho quando a obra ou o serviço do equipamento muda no cadastro.</p></section>}
    </>
  )
}
