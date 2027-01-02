import { useState, useEffect } from 'react'
import { sb, q } from '../lib/sb'
import { Anexos } from '../lib/Anexos'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'
import { useDados, Erro, Carregando, Selo, Modal, brl, num, dataBR, mesBR, hojeISO, fimDoMes, soma, tentar, avisar } from '../lib/util'
import { useApp } from '../App'
import { LeituraIA, aplicarLeitura } from '../lib/LeituraIA'
import { ligada } from '../lib/ferramentas'

// campos do abastecimento lidos pela foto (bomba, cupom ou ficha): as chaves são as colunas do lançamento, para a comparação foto × lançado
const ABAST_CAB = [{ k: 'data', l: 'Data', t: 'd' }, { k: 'abast_hora', l: 'Hora', t: 'h' }, { k: 'litros', l: 'Litros abastecidos', t: 'n' }, { k: 'medidor_abast', l: 'Horímetro ou odômetro do equipamento', t: 'n' },
  { k: 'encerrante_ini', l: 'Encerrante inicial da bomba', t: 'n' }, { k: 'encerrante_fim', l: 'Encerrante final da bomba', t: 'n' }]

const ORIGEM = { tanque: 'Tanque da obra', comboio: 'Comboio', posto: 'Posto', cartao: 'Cartão combustível' }
const SIT = { ok: ['dentro do padrão', 'ok'], fora: ['fora do padrão', 'ruim'], primeiro: ['primeiro abastecimento', ''], sem_medidor: ['sem leitura do medidor', 'alerta'], sem_avanco: ['medidor não avançou', 'alerta'], sem_referencia: ['sem referência no cadastro', ''] }
const ENC = { ok: ['confere', 'ok'], difere: ['não fecha com os litros', 'ruim'], salto: ['não continua a leitura anterior', 'alerta'] }
const nn = (x) => (x === '' || x == null ? null : Number(String(x).replace(',', '.')))
const mesesAtras = (comp, n) => { const [a, m] = comp.split('-').map(Number); return new Date(Date.UTC(a, m - 1 - n, 1)).toISOString().slice(0, 10) }
const placaDe = (e) => [e.codigo, e.placa].filter(Boolean).join(' · ')
const escH = (x) => String(x ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]))
// ficha de abastecimento em branco, para o operador da melosa ou do tanque preencher no campo; as colunas são as do controle usado na obra
function fichaEmBranco(obra) {
  const w = window.open('', '_blank'); if (!w) { avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.', 'ruim'); return }
  const cols = ['Data', 'Prefixo / placa', 'Hodômetro / horímetro do equipamento', 'Quantidade (L)', 'Encerrante inicial', 'Encerrante final', 'Assinatura do operador da melosa', 'Assinatura do motorista / operador', 'Observação']
  w.document.write(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>Ficha de abastecimento · ${escH(obra.codigo)}</title><style>
    @page{size:A4 landscape;margin:10mm} body{font:12px Arial,sans-serif;color:#000;margin:0} h1{font-size:16px;margin:0 0 2px} h2{font-size:12px;font-weight:normal;margin:0 0 8px}
    .cab{display:grid;grid-template-columns:repeat(4,1fr);gap:6px 18px;margin:0 0 8px} .cab div{border-bottom:1px solid #000;padding:10px 0 2px;font-size:11px}
    table{width:100%;border-collapse:collapse} th,td{border:1px solid #000;padding:4px} th{background:#eee;font-size:10px} td{height:24px}
    .ass{display:grid;grid-template-columns:repeat(3,1fr);gap:30px;margin-top:34px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px;font-size:11px}
  </style></head><body><h1>Controle de abastecimento</h1><h2>EAR · DAS Engenharia · ${escH(obra.codigo)} · ${escH(obra.nome)}</h2>
  <div class="cab"><div>Tanque / comboio:</div><div>Combustível:</div><div>Encerrante no início do dia:</div><div>Encerrante no fim do dia:</div></div>
  <table><thead><tr>${cols.map((c) => `<th>${c}</th>`).join('')}</tr></thead><tbody>${Array.from({ length: 18 }, () => `<tr>${cols.map(() => '<td></td>').join('')}</tr>`).join('')}</tbody></table>
  <div class="ass"><div>Operador da melosa / frentista</div><div>ADM de equipamentos (lançamento)</div><div>Encarregado</div></div><script>window.onload=()=>window.print()</script></body></html>`); w.document.close()
}

// Combustível: abastecimento por equipamento (placa, litros, medidor, encerrante e foto), consumo entre abastecimentos com alerta que não bloqueia,
// tanques com entradas, saídas e saldo, e histórico de preço, litros e valor por combustível.
export default function Abastecimentos({ mes, eqs, ops, edita, aoMudar }) {
  const { obra, servicos, regra } = useApp()
  const comp = mes + '-01'; const fim = fimDoMes(comp)
  const [n, setN] = useState(0); const mudou = () => { setN((x) => x + 1); aoMudar && aoMudar() }
  const [form, setForm] = useState(null); const [fotos, setFotos] = useState(null); const [busca, setBusca] = useState(''); const [meses, setMeses] = useState(6)
  const exigeFoto = (regra ? regra('abast_foto_obrigatoria', false) : false) === true
  const { dados, erro } = useDados(async () => {
    const [lista, tanques, deps, combs] = await Promise.all([q(sb.rpc('abastecimentos', { p_obra: obra.id, p_ini: comp, p_fim: fim })), q(sb.rpc('tanques_resumo', { p_obra: obra.id, p_ini: comp, p_fim: fim })),
      sb.from('depositos').select('id, nome, insumo_id').eq('obra_id', obra.id).eq('ativo', true).not('insumo_id', 'is', null).order('nome').then((r) => r.data || []),
      sb.from('insumos').select('id, descricao').eq('combustivel', true).order('descricao').then((r) => r.data || [])])
    return { lista, tanques, deps, combs } }, [obra.id, mes, n])
  const hIni = mesesAtras(comp, meses - 1)
  const { dados: hist } = useDados(async () => { const [porMes, compras] = await Promise.all([q(sb.rpc('combustivel_historico', { p_obra: obra.id, p_ini: hIni, p_fim: fim })), q(sb.rpc('combustivel_compras', { p_obra: obra.id, p_ini: hIni, p_fim: fim }))])
    return { porMes, compras } }, [obra.id, mes, meses, n])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const L = dados.lista; const t = busca.trim().toLowerCase()
  const vis = t ? L.filter((a) => `${a.codigo} ${a.placa || ''} ${a.descricao}`.toLowerCase().includes(t)) : L
  const fora = L.filter((a) => a.situacao === 'fora'); const semFoto = L.filter((a) => !a.fotos); const encRuim = L.filter((a) => a.enc_situacao && a.enc_situacao !== 'ok')
  // consumo médio do mês por equipamento: litros ÷ uso, só nos abastecimentos em que dá para medir o uso desde o anterior
  const porEq = Object.values(L.reduce((m, a) => { const e = (m[a.equipamento_id] ||= { a, litros: 0, lUso: 0, uso: 0, nAb: 0, fora: 0 }); e.litros += Number(a.litros); e.nAb++
    if (a.uso > 0) { e.lUso += Number(a.litros); e.uso += Number(a.uso) } if (a.situacao === 'fora') e.fora++; return m }, {}))
    .map((e) => ({ ...e, medio: e.uso > 0 ? (e.a.unidade === 'km/L' ? e.uso / e.lUso : e.lUso / e.uso) : null })).sort((x, y) => x.a.codigo.localeCompare(y.a.codigo))
  const piorQue = (e) => e.medio != null && e.a.limite != null && (e.a.unidade === 'km/L' ? e.medio < e.a.limite : e.medio > e.a.limite)
  const excluir = async (a) => { const r = await q(sb.from('equip_apontamentos').select('horas_trab, horas_paradas, horas_manutencao, horas_disposicao').eq('id', a.id).single())
    if (Number(r.horas_trab) + Number(r.horas_paradas) + Number(r.horas_manutencao) + Number(r.horas_disposicao) > 0) return avisar('Este lançamento também tem horas do equipamento. Corrija os litros pelo botão Editar ou trate o registro em “Apontamento diário”.', 'alerta')
    const m = await pedirMotivo(`O abastecimento de ${num(a.litros)} L de ${placaDe(a)} em ${dataBR(a.data)} será excluído.`); m && tentar(() => excluirMotivo('equip_apontamentos', a.id, m), mudou) }
  const combsHist = hist ? [...new Set(hist.porMes.map((h) => h.combustivel))].sort() : []

  return (<>
    <p className="nota">Cada abastecimento registra o equipamento com a placa, os litros, a leitura do horímetro ou do odômetro, o encerrante da bomba e a foto. O consumo é calculado sobre o uso desde o abastecimento anterior;
      fora do padrão do cadastro (com o desvio de {num(obra.consumo_desvio_pct ?? 10)}% aceito pela obra), o sistema avisa na hora e notifica o engenheiro, o controller e o administrativo de equipamentos, <b>sem impedir o lançamento</b>.</p>
    <div className="cartoes">
      <div className="kpi"><span>Litros abastecidos</span><b>{num(soma(L, (x) => x.litros), 0)}</b><small>{L.length} abastecimento(s) em {mesBR(comp)}</small></div>
      <div className="kpi"><span>Valor estimado</span><b>{brl(soma(L, (x) => x.valor))}</b><small>litros × preço médio das compras</small></div>
      <div className="kpi"><span>Consumo fora do padrão</span><b className={fora.length ? 'neg' : ''}>{fora.length}</b><small>{fora.length ? [...new Set(fora.map((a) => a.codigo))].slice(0, 4).join(', ') : 'nenhum no mês'}</small></div>
      <div className="kpi"><span>Sem foto</span><b>{semFoto.length}</b><small>{exigeFoto ? 'a foto é obrigatória nesta obra' : 'a foto é opcional nesta obra'}</small></div>
      <div className="kpi"><span>Encerrante a revisar</span><b className={encRuim.length ? 'neg' : ''}>{encRuim.length}</b><small>leitura da bomba que não fecha</small></div>
    </div>

    <section className="bloco"><div className="bloco-topo"><h3>Tanques: entradas, saídas e saldo de {mesBR(comp)}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Tanque</th><th>Combustível</th><th className="dir">Saldo inicial</th><th className="dir">Entradas</th><th className="dir">Abastecimentos</th><th className="dir">Outros movimentos</th><th className="dir">Saldo final</th><th className="dir">Mínimo</th><th>Último movimento</th></tr></thead>
        <tbody>{dados.tanques.map((k) => <tr key={k.deposito_id}><td>{k.tanque}</td><td>{k.combustivel}</td><td className="dir">{num(k.saldo_ini, 0)}</td><td className="dir">{num(k.entradas, 0)}</td><td className="dir">{num(k.abastecimentos, 0)}</td><td className="dir">{num(k.outras, 0)}</td>
          <td className="dir">{k.minimo != null && Number(k.saldo_fim) < Number(k.minimo) ? <Selo tom="ruim">{num(k.saldo_fim, 0)} {k.unidade}</Selo> : <b>{num(k.saldo_fim, 0)} {k.unidade}</b>}</td><td className="dir">{k.minimo != null ? num(k.minimo, 0) : '—'}</td><td>{dataBR(k.ultimo)}</td></tr>)}
          {!dados.tanques.length && <tr><td colSpan="9" className="vazio">Nenhum tanque cadastrado. Em Materiais e estoque, cadastre o depósito e informe nele o combustível.</td></tr>}</tbody></table></div>
      <p className="nota">Entradas são as notas e os tickets de combustível com o tanque informado. Outros movimentos são transferências, inventário e requisições, lançados em Materiais e estoque. Em vermelho, saldo abaixo do mínimo do tanque.</p></section>

    <section className="bloco"><div className="bloco-topo"><h3>Abastecimentos de {mesBR(comp)}</h3>
      <div className="linha"><input className="busca" style={{ width: 260 }} placeholder="Filtrar por código, placa ou descrição" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label="Filtrar abastecimentos" />
        <button className="sec" onClick={() => window.print()}>Imprimir</button><button className="sec" onClick={() => fichaEmBranco(obra)}>Ficha em branco</button>{edita && <button data-grava onClick={() => setForm({})}>+ Abastecimento</button>}</div></div>
      <div className="rolagem"><table><thead><tr><th>Data</th><th>Equipamento e placa</th><th>Origem</th><th className="dir">Litros</th><th className="dir">Medidor</th><th className="dir">Uso</th><th className="dir">Consumo</th><th>Encerrante</th><th className="dir">Valor</th><th>Foto</th><th /></tr></thead>
        <tbody>{vis.map((a) => <tr key={a.id} className={a.situacao === 'fora' ? 'acima' : ''}><td>{dataBR(a.data)}{a.hora && <><br /><small className="nota">{a.hora}</small></>}</td>
          <td><span style={{ whiteSpace: 'nowrap' }}><b>{a.codigo}</b>{a.placa ? ' · ' + a.placa : ''}</span><br /><small className="nota">{a.descricao}{a.responsavel ? ' · abastecido por ' + a.responsavel : ''}</small></td>
          <td>{ORIGEM[a.origem] || '—'}<br /><small className="nota">{[a.tanque, a.combustivel].filter(Boolean).join(' · ') || 'combustível não informado'}</small></td>
          <td className="dir"><b>{num(a.litros)}</b></td><td className="dir">{a.medidor != null ? num(a.medidor, 1) : '—'}</td>
          <td className="dir">{a.uso > 0 ? `${num(a.uso, 1)} ${a.unidade === 'km/L' ? 'km' : 'h'}` : '—'}{a.uso > 0 && a.data_ant && <><br /><small className="nota">desde {dataBR(a.data_ant)}</small></>}</td>
          <td className="dir">{a.consumo != null ? <><Selo tom={SIT[a.situacao]?.[1]}>{num(a.consumo)} {a.unidade}</Selo><br /></> : null}<small className="nota">{a.situacao === 'ok' || a.situacao === 'fora' ? `referência ${num(a.referencia)} · limite ${num(a.limite)}` : SIT[a.situacao]?.[0]}</small></td>
          <td>{a.encerrante_ini != null || a.encerrante_fim != null ? <><span style={{ whiteSpace: 'nowrap' }}>{num(a.encerrante_ini, 1)} → {num(a.encerrante_fim, 1)}</span>{a.enc_situacao && <><br /><Selo tom={ENC[a.enc_situacao][1]}>{ENC[a.enc_situacao][0]}</Selo></>}</> : '—'}</td>
          <td className="dir" style={{ whiteSpace: 'nowrap' }}>{a.valor != null ? brl(a.valor) : '—'}{a.preco != null && <><br /><small className="nota">{brl(a.preco)}/L</small></>}</td>
          <td><button data-grava={a.fotos ? undefined : ''} className="link" onClick={() => setFotos(a)}>{a.fotos ? `Fotos (${a.fotos})` : edita ? 'Anexar' : 'Sem foto'}</button></td>
          <td className="acoes">{edita && !a.fechado && <><button data-grava className="link" onClick={() => setForm(a)}>Editar</button><button data-grava className="link perigo" onClick={() => excluir(a)}>Excluir</button></>}</td></tr>)}
          {!vis.length && <tr><td colSpan="11" className="vazio">{L.length ? 'Nenhum abastecimento com este filtro.' : 'Nenhum abastecimento lançado no mês.'}</td></tr>}</tbody></table></div>
      <p className="nota">Consumo = litros do abastecimento ÷ uso do equipamento desde o abastecimento anterior (horímetro: L/h; odômetro: km/L). O encerrante confere quando final − inicial dá os litros lançados e a leitura inicial continua a final do abastecimento anterior no mesmo tanque.
        Os litros com tanque informado baixam o estoque de combustível da obra. Os abastecimentos lançados em “Apontamento diário” e os do cartão combustível também aparecem aqui.</p></section>

    <section className="bloco"><div className="bloco-topo"><h3>Consumo médio por equipamento em {mesBR(comp)}</h3></div>
      <div className="rolagem"><table><thead><tr><th>Equipamento e placa</th><th className="dir">Abastecimentos</th><th className="dir">Litros</th><th className="dir">Uso medido</th><th className="dir">Consumo médio</th><th className="dir">Referência</th><th className="dir">Limite</th><th>Situação</th></tr></thead>
        <tbody>{porEq.map((e) => <tr key={e.a.equipamento_id}><td><b>{e.a.codigo}</b>{e.a.placa ? ' · ' + e.a.placa : ''}<br /><small className="nota">{e.a.descricao}</small></td><td className="dir">{e.nAb}</td><td className="dir">{num(e.litros)}</td>
          <td className="dir">{e.uso > 0 ? `${num(e.uso, 1)} ${e.a.unidade === 'km/L' ? 'km' : 'h'}` : '—'}</td><td className="dir">{e.medio != null ? `${num(e.medio)} ${e.a.unidade}` : '—'}</td>
          <td className="dir">{e.a.referencia != null ? `${num(e.a.referencia)} ${e.a.unidade}` : '—'}</td><td className="dir">{e.a.limite != null ? num(e.a.limite) : '—'}</td>
          <td>{e.medio == null ? <small className="nota">falta leitura do medidor</small> : e.a.referencia == null ? <small className="nota">informe o consumo padrão no cadastro</small> : piorQue(e) ? <Selo tom="ruim">fora do padrão</Selo> : <Selo tom="ok">dentro do padrão</Selo>}
            {e.fora > 0 && <small className="nota"> · {e.fora} abastecimento(s) com alerta</small>}</td></tr>)}
          {!porEq.length && <tr><td colSpan="8" className="vazio">Sem abastecimentos no mês.</td></tr>}</tbody></table></div></section>

    <section className="bloco"><div className="bloco-topo"><h3>Histórico por combustível: preço, litros e valor</h3>
      <label className="linha">Período <select value={meses} onChange={(e) => setMeses(Number(e.target.value))} aria-label="Período do histórico"><option value="3">3 meses</option><option value="6">6 meses</option><option value="12">12 meses</option><option value="24">24 meses</option></select></label></div>
      {!hist ? <Carregando /> : <>
        <div className="cartoes">{combsHist.map((c) => { const hs = hist.porMes.filter((h) => h.combustivel === c); const l = soma(hs, (x) => x.comprado_l); const v = soma(hs, (x) => x.comprado_valor)
          return <div className="kpi" key={c}><span>{c}</span><b>{l > 0 ? brl(v / l) + '/L' : '—'}</b><small>{num(l, 0)} L comprados · {brl(v)} · {num(soma(hs, (x) => x.abastecido_l), 0)} L abastecidos</small></div> })}</div>
        <div className="rolagem"><table><thead><tr><th>Mês</th><th>Combustível</th><th className="dir">Compras</th><th className="dir">Litros comprados</th><th className="dir">Valor comprado</th><th className="dir">Preço médio</th><th className="dir">Menor</th><th className="dir">Maior</th><th className="dir">Abastecimentos</th><th className="dir">Litros abastecidos</th><th className="dir">Valor abastecido</th></tr></thead>
          <tbody>{hist.porMes.map((h) => <tr key={h.mes + h.combustivel}><td>{mesBR(h.mes)}</td><td>{h.combustivel}</td><td className="dir">{h.compras}</td><td className="dir">{num(h.comprado_l, 0)}</td><td className="dir">{brl(h.comprado_valor)}</td>
            <td className="dir">{h.preco_medio != null ? brl(h.preco_medio) : '—'}</td><td className="dir">{h.preco_min != null ? brl(h.preco_min) : '—'}</td><td className="dir">{h.preco_max != null ? brl(h.preco_max) : '—'}</td>
            <td className="dir">{h.abastecimentos}</td><td className="dir">{num(h.abastecido_l, 0)}</td><td className="dir">{h.abastecido_valor != null ? brl(h.abastecido_valor) : '—'}</td></tr>)}
            {!hist.porMes.length && <tr><td colSpan="11" className="vazio">Sem compras nem abastecimentos no período.</td></tr>}</tbody></table></div>
        <h4 style={{ margin: '14px 0 6px' }}>Preço a cada compra</h4>
        <div className="rolagem" style={{ maxHeight: 360 }}><table><thead><tr><th>Data</th><th>Combustível</th><th>Origem</th><th>Fornecedor ou posto</th><th>Documento</th><th className="dir">Litros</th><th className="dir">Preço/L</th><th className="dir">Valor</th><th className="dir">Sobre a compra anterior</th></tr></thead>
          <tbody>{hist.compras.map((c, i) => <tr key={i}><td>{dataBR(c.data)}</td><td>{c.combustivel}</td><td>{c.origem === 'cartao' ? 'Cartão combustível' : 'Nota de compra'}</td><td>{c.fornecedor || '—'}</td><td>{c.documento || '—'}</td><td className="dir">{num(c.litros, 0)}</td><td className="dir">{brl(c.preco)}</td><td className="dir">{brl(c.valor)}</td>
            <td className="dir">{c.variacao_pct == null ? '—' : <Selo tom={c.variacao_pct > 0 ? 'ruim' : c.variacao_pct < 0 ? 'ok' : ''}>{c.variacao_pct > 0 ? '+' : ''}{num(c.variacao_pct, 1)}%</Selo>}</td></tr>)}
            {!hist.compras.length && <tr><td colSpan="9" className="vazio">Nenhuma compra de combustível no período. Marque o insumo como combustível no cadastro para ele entrar aqui.</td></tr>}</tbody></table></div>
        <p className="nota">Comprado: notas de compra dos insumos marcados como combustível e transações do cartão combustível. Abastecido: litros lançados nos equipamentos, valorizados pelo preço médio das compras dos 90 dias anteriores (no cartão, pelo valor da transação).</p></>}</section>

    {form && <Formulario a={form} mes={mes} eqs={eqs} ops={ops} deps={dados.deps} combs={dados.combs} servicos={servicos} obra={obra} exigeFoto={exigeFoto} onClose={() => setForm(null)} aoSalvar={() => { setForm(null); mudou() }} />}
    {fotos && <Modal titulo={`Fotos do abastecimento · ${placaDe(fotos)} · ${dataBR(fotos.data)}`} onClose={() => { setFotos(null); mudou() }} largo>
      <Anexos tipo="abastecimento" refId={fotos.id} obraId={obra.id} titulo="Fotos da bomba, do medidor ou do cupom" podeAnexar={edita} podeRemover={false} sugestao="Foto do abastecimento" /></Modal>}
  </>)
}

// `gravar`: usado pela tela de campo para guardar o abastecimento (e as fotos) no aparelho em vez de enviar na hora
export function Formulario({ a, mes, eqs, ops, deps, combs, servicos, obra, exigeFoto, onClose, aoSalvar, gravar }) {
  const novo = !a.id; const hoje = hojeISO()
  const [f, setF] = useState(() => ({ data: a.data || (hoje.slice(0, 7) === mes ? hoje : mes + '-01'), hora: a.hora || '', equipamento_id: a.equipamento_id || '', servico: a.servico || '', litros: a.litros ?? '', medidor: a.medidor ?? '',
    origem: a.origem || (deps.length ? 'tanque' : 'posto'), deposito_id: a.deposito_id || (deps.length === 1 ? deps[0].id : ''), comb_insumo_id: a.comb_insumo_id || '', encerrante_ini: a.encerrante_ini ?? '', encerrante_fim: a.encerrante_fim ?? '',
    responsavel: a.responsavel || '', operador_id: a.operador_id || '', obs: a.obs || '' }))
  const [arqs, setArqs] = useState([]); const [ant, setAnt] = useState(null); const [ocupado, setOcupado] = useState(false)
  const set = (k, v) => setF((x) => ({ ...x, [k]: v }))
  const { eh } = useApp(); const podeIA = !gravar && eh('diretor', 'engenheiro', 'adm_equip'); const [ia, setIa] = useState(false); const [leitura, setLeitura] = useState(null)
  // leitura da foto: preenche litros, medidor e encerrantes para conferência; o equipamento e o serviço continuam sendo escolha de quem lança
  const usarLeitura = (d, leituraId, arquivo) => { const x = d.campos || {}
    setF((y) => ({ ...y, data: x.data || y.data, hora: x.abast_hora || y.hora, litros: x.litros || y.litros, medidor: x.medidor_abast || y.medidor, encerrante_ini: x.encerrante_ini || y.encerrante_ini, encerrante_fim: x.encerrante_fim || y.encerrante_fim }))
    if (arquivo && !arqs.some((a) => a.name === arquivo.name && a.size === arquivo.size)) setArqs((a) => [...a, arquivo])
    setLeitura({ id: leituraId, dados: d }); setIa(false); avisar('Leitura aplicada. Confira os valores com a foto e grave.', 'ok') }
  const eq = eqs.find((e) => e.id === f.equipamento_id); const odo = eq?.medidor === 'odometro'; const doTanque = ['tanque', 'comboio'].includes(f.origem)
  // último abastecimento do equipamento e última leitura da bomba do tanque: base da prévia do consumo e da sugestão do encerrante
  useEffect(() => { let vivo = true; if (!f.equipamento_id || !f.data || !navigator.onLine) { setAnt(null); return }
    (async () => { let c = sb.from('equip_apontamentos').select('id, data, medidor_abast, medidor_fim').eq('equipamento_id', f.equipamento_id).gt('litros', 0).lte('data', f.data).order('data', { ascending: false }).limit(5)
      const { data } = await c; const u = (data || []).find((x) => x.id !== a.id && (x.medidor_abast ?? x.medidor_fim) != null); if (vivo) setAnt(u ? { data: u.data, med: Number(u.medidor_abast ?? u.medidor_fim) } : null) })()
    return () => { vivo = false } }, [f.equipamento_id, f.data])
  useEffect(() => { let vivo = true; if (!novo || !doTanque || !f.deposito_id || f.encerrante_ini !== '' || !navigator.onLine) return
    sb.from('equip_apontamentos').select('encerrante_fim').eq('deposito_id', f.deposito_id).not('encerrante_fim', 'is', null).lte('data', f.data).order('data', { ascending: false }).order('encerrante_fim', { ascending: false }).limit(1)
      .then(({ data }) => { if (vivo && data?.[0]) setF((x) => (x.encerrante_ini === '' ? { ...x, encerrante_ini: String(data[0].encerrante_fim) } : x)) })
    return () => { vivo = false } }, [f.deposito_id, f.origem])
  const escolherEq = (id) => { const e = eqs.find((x) => x.id === id); setF((x) => ({ ...x, equipamento_id: id, servico: x.servico || e?.servico || '', operador_id: x.operador_id || e?.operador_id || '' })) }
  const litros = nn(f.litros), med = nn(f.medidor), ei = nn(f.encerrante_ini), ef = nn(f.encerrante_fim)
  const uso = med != null && ant ? med - ant.med : null
  const cons = uso > 0 && litros > 0 ? (odo ? uso / litros : litros / uso) : null
  const ref = Number(eq?.consumo_padrao) || null; const tol = Number(obra.consumo_desvio_pct ?? 10) / 100
  const limite = ref ? (odo ? ref * (1 - tol) : ref * (1 + tol)) : null
  const foraPadrao = cons != null && limite != null && (odo ? cons < limite : cons > limite)
  const encDif = ei != null && ef != null && litros != null ? ef - ei - litros : null
  const salvar = async (ev) => { ev.preventDefault()
    if (!(litros > 0)) return avisar('Informe os litros abastecidos.')
    if (doTanque && deps.length && !f.deposito_id) return avisar('Informe de qual tanque saiu o combustível.')
    if (ei != null && ef != null && ef < ei) return avisar('O encerrante final não pode ser menor que o inicial.')
    if (exigeFoto && novo && !arqs.length && !a.fotosGuardadas) return avisar('Nesta obra o abastecimento só é lançado com foto (Regras da empresa).')
    setOcupado(true)
    await tentar(async () => {
      const reg = { data: f.data, abast_hora: f.hora || null, equipamento_id: f.equipamento_id, servico: f.servico, litros, medidor_abast: med, abast_origem: f.origem, deposito_id: doTanque ? f.deposito_id || null : null,
        comb_insumo_id: doTanque ? null : f.comb_insumo_id || null, encerrante_ini: doTanque ? ei : null, encerrante_fim: doTanque ? ef : null, abast_resp: f.responsavel || null, operador_id: f.operador_id || null, obs: f.obs || null }
      if (gravar) return gravar(reg, arqs)
      const id = novo ? (await q(sb.from('equip_apontamentos').insert({ ...reg, obra_id: obra.id, horas_trab: 0, horas_paradas: 0 }).select('id').single())).id : (await q(sb.from('equip_apontamentos').update(reg).eq('id', a.id).select('id').single())).id
      const falhas = []
      for (const arq of arqs) { const p = `${obra.id}/abastecimento/${id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
        const { error } = await sb.storage.from('anexos').upload(p, arq)
        if (error) { falhas.push(arq.name); continue }
        const r = await sb.from('anexos_doc').insert({ obra_id: obra.id, tipo: 'abastecimento', ref_id: id, descricao: 'Foto do abastecimento', path: p }); if (r.error) falhas.push(arq.name) }
      if (leitura) await aplicarLeitura(leitura.id, leitura.dados, 'equip_apontamentos', id)
      const c = (await q(sb.rpc('abast_conferir', { p_id: id })))[0]
      if (falhas.length) avisar(`Abastecimento gravado, mas ${falhas.length} foto(s) não subiram (${falhas.join(', ')}). Anexe de novo pela coluna Foto.`, 'alerta')
      if (c?.situacao === 'fora') avisar(`Abastecimento gravado. Atenção: consumo de ${num(c.consumo)} ${c.unidade}, fora do padrão (referência ${num(c.referencia)}, limite ${num(c.limite)}). Confira a leitura do medidor e os litros.`, 'alerta')
      else avisar('Abastecimento gravado.', 'ok')
    }, aoSalvar)
    setOcupado(false) }

  return (<Modal titulo={novo ? 'Novo abastecimento' : `Abastecimento · ${placaDe(a)} · ${dataBR(a.data)}`} onClose={onClose} largo>
    <form onSubmit={salvar}>
      <div className="form">
        <label><span>Data *</span><input type="date" required max={hoje} value={f.data} onChange={(e) => set('data', e.target.value)} aria-label="Data do abastecimento" /></label>
        <label><span>Hora</span><input type="time" value={f.hora} onChange={(e) => set('hora', e.target.value)} aria-label="Hora do abastecimento" /></label>
        <label style={{ gridColumn: 'span 2' }}><span>Equipamento (código · placa) *</span><select required value={f.equipamento_id} onChange={(e) => escolherEq(e.target.value)} aria-label="Equipamento">
          <option value="">Selecione</option>{eqs.filter((e) => e.ativo || e.id === f.equipamento_id).map((e) => <option key={e.id} value={e.id}>{placaDe(e)} · {e.descricao}</option>)}</select>
          {eq && <small>{eq.placa ? 'Placa ' + eq.placa + ' · ' : 'Sem placa no cadastro · '}{ref ? `referência ${num(ref)} ${odo ? 'km/L' : 'L/h'}` : 'sem consumo padrão no cadastro'}{eq.tanque_l ? ` · tanque de ${num(eq.tanque_l, 0)} L` : ''}</small>}</label>
        <label><span>Serviço *</span><select required value={f.servico} onChange={(e) => set('servico', e.target.value)} aria-label="Serviço"><option value="">Selecione</option>{servicos.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo}</option>)}</select></label>
        <label><span>Litros *</span><input type="number" step="any" min="0" required value={f.litros} onChange={(e) => set('litros', e.target.value)} aria-label="Litros abastecidos" />
          {eq?.tanque_l && litros > Number(eq.tanque_l) && <small className="neg">Acima da capacidade do tanque do equipamento ({num(eq.tanque_l, 0)} L).</small>}</label>
        <label><span>{odo ? 'Odômetro (km)' : 'Horímetro (h)'} no abastecimento</span><input type="number" step="any" min="0" value={f.medidor} onChange={(e) => set('medidor', e.target.value)} aria-label="Medidor no abastecimento" />
          <small>{ant ? `Anterior: ${num(ant.med, 1)} em ${dataBR(ant.data)}` : f.equipamento_id ? 'Primeiro abastecimento com leitura deste equipamento.' : ''}</small></label>
        <label><span>Abastecido por</span><select value={f.origem} onChange={(e) => set('origem', e.target.value)} aria-label="Abastecido por">{Object.entries(ORIGEM).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
        {doTanque ? <label><span>Tanque{deps.length ? ' *' : ''}</span><select value={f.deposito_id} onChange={(e) => set('deposito_id', e.target.value)} aria-label="Tanque"><option value="">{deps.length ? 'Selecione' : 'Nenhum tanque cadastrado'}</option>{deps.map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select>
          <small>Os litros baixam o estoque deste tanque.</small></label>
          : <label><span>Combustível</span><select value={f.comb_insumo_id} onChange={(e) => set('comb_insumo_id', e.target.value)} aria-label="Combustível"><option value="">Não informado</option>{combs.map((c) => <option key={c.id} value={c.id}>{c.descricao}</option>)}</select></label>}
        {doTanque && <><label><span>Encerrante inicial da bomba</span><input type="number" step="any" min="0" value={f.encerrante_ini} onChange={(e) => set('encerrante_ini', e.target.value)} aria-label="Encerrante inicial" /></label>
          <label><span>Encerrante final da bomba</span><input type="number" step="any" min="0" value={f.encerrante_fim} onChange={(e) => set('encerrante_fim', e.target.value)} aria-label="Encerrante final" />
            {encDif != null && <small className={Math.abs(encDif) > 0.5 ? 'neg' : ''}>{Math.abs(encDif) > 0.5 ? `Final − inicial dá ${num(ef - ei)} L, e foram lançados ${num(litros)} L.` : 'Confere com os litros.'}</small>}</label></>}
        <label><span>Quem abasteceu (operador da melosa ou frentista)</span><input value={f.responsavel} onChange={(e) => set('responsavel', e.target.value)} aria-label="Quem abasteceu" /></label>
        <label><span>Operador ou motorista do equipamento</span><select value={f.operador_id} onChange={(e) => set('operador_id', e.target.value)} aria-label="Operador ou motorista"><option value="">—</option>{ops.map((c) => <option key={c.id} value={c.id}>{`${c.chapa || ''} ${c.nome}`.trim()}</option>)}</select></label>
        <label style={{ gridColumn: 'span 2' }}><span>Foto do abastecimento{exigeFoto && novo ? ' *' : ''}</span><input type="file" accept="image/*" capture="environment" multiple onChange={(e) => setArqs([...e.target.files])} aria-label="Foto do abastecimento" />
          <small>Bomba, medidor do equipamento ou cupom do posto. No celular, abre a câmera.{arqs.length ? ` ${arqs.length} arquivo(s) escolhido(s).` : ''}{!novo && a.fotos ? ` Já há ${a.fotos} foto(s) anexada(s).` : ''}{gravar && a.fotosGuardadas ? ` ${a.fotosGuardadas} foto(s) já guardada(s) no aparelho.` : ''}{podeIA && ligada('recurso:leitura_foto') && <> <button data-grava type="button" className="link" onClick={() => setIa(true)}>Ler a foto e preencher</button></>}</small></label>
        {ia && <LeituraIA tipo="abastecimento" titulo="Leitura da foto do abastecimento" campos={ABAST_CAB} arquivo={arqs[0] || null} onUsar={usarLeitura} onClose={() => setIa(false)} />}
        <label style={{ gridColumn: '1 / -1' }}><span>Observação</span><input value={f.obs} onChange={(e) => set('obs', e.target.value)} aria-label="Observação" /></label>
      </div>
      {cons != null && <p className={foraPadrao ? 'aviso' : 'nota'} role="status"><b>Consumo desde o abastecimento anterior: {num(cons)} {odo ? 'km/L' : 'L/h'}</b> ({num(uso, 1)} {odo ? 'km' : 'h'} de uso).
        {limite != null ? (foraPadrao ? ` Fora do padrão: referência ${num(ref)}, limite ${num(limite)}. O abastecimento será gravado mesmo assim e o alerta segue para o engenheiro, o controller e o administrativo de equipamentos.` : ` Dentro do padrão (referência ${num(ref)}, limite ${num(limite)}).`) : ' Sem consumo padrão no cadastro do equipamento para comparar.'}</p>}
      {uso != null && uso <= 0 && <p className="aviso">A leitura do medidor não avançou sobre o abastecimento anterior ({num(ant.med, 1)}). Confira a leitura; o consumo deste abastecimento não será calculado.</p>}
      <div className="form-acoes"><button type="button" className="sec" onClick={onClose}>Cancelar</button><button data-grava type="submit" disabled={ocupado}>{ocupado ? 'Gravando…' : gravar ? 'Guardar no aparelho e enviar' : novo ? 'Lançar abastecimento' : 'Salvar'}</button></div>
    </form></Modal>)
}
