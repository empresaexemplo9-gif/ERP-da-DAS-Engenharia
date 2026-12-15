import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, Carregando, Selo, num, dataBR, hojeISO, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'

const n = (v) => { const x = Number(String(v ?? '').replace(',', '.')); return Number.isFinite(x) ? x : 0 }
const ext = (l) => Math.max(0, (n(l.estaca_fim) - n(l.estaca_ini)) * 20)           // 1 estaca = 20 m
const horas = (a, b) => { if (!a || !b) return 0; const [h1, m1] = a.split(':').map(Number), [h2, m2] = b.split(':').map(Number); let d = h2 * 60 + m2 - h1 * 60 - m1; if (d < 0) d += 1440; return d / 60 }
const E = [{ k: 'estaca_ini', l: 'Estaca inicial', t: 'n' }, { k: 'estaca_fim', l: 'Estaca final', t: 'n' }]

// Cada tipo: campos do cabeçalho, campos da linha (na ordem do papel), colunas calculadas por linha e o resumo da ficha.
// "qtd" é o que vai para a produção ao conferir (null = ficha só de controle).
export const TIPOS = {
  viagens: { nome: 'Viagens de caminhão (terraplenagem, cascalho)', linhasPapel: 21,
    cab: [{ k: 'material', l: 'Material' }, { k: 'placa', l: 'Placa / prefixo' }, { k: 'contratada', l: 'Contratada' }, { k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }, { k: 'estaca_origem', l: 'Estaca da jazida / origem', t: 'n' }, { k: 'dmt', l: 'DMT informada (km)', t: 'n', d: 'Em branco: calcula pela estaca de origem e de descarga.' }, { k: 'dt_min', l: 'DT mínimo (km)', t: 'n' }],
    lin: [{ k: 'saida', l: 'Saída', t: 'h' }, { k: 'chegada', l: 'Chegada', t: 'h' }, { k: 'material', l: 'Material' }, { k: 'estaca', l: 'Descarga (estaca)', t: 'n' }],
    calc: (c, ls) => { const v = ls.length, vol = v * n(c.capacidade); const dist = ls.filter((l) => l.estaca !== '' && l.estaca != null && c.estaca_origem !== '' && c.estaca_origem != null).map((l) => Math.abs(n(l.estaca) - n(c.estaca_origem)) * 0.02)
      const dmt = Math.max(n(c.dmt) || (dist.length ? soma(dist, (x) => x) / dist.length : 0), n(c.dt_min))
      return { res: [['Viagens', v, ''], ['Volume (viagens × capacidade)', vol, 'm³'], ['DMT', dmt, 'km'], ['Momento de transporte', vol * dmt, 'm³·km']], qtd: vol, un: 'm³' } } },
  usina: { nome: 'Usina: tickets de pesagem de massa', linhasPapel: 25,
    cab: [{ k: 'faixa', l: 'Faixa do CBUQ' }],
    lin: [{ k: 'ticket', l: 'Nº do ticket' }, { k: 'placa', l: 'Placa' }, { k: 'hora', l: 'Hora de saída', t: 'h' }, { k: 'bruto', l: 'Bruto (t)', t: 'n' }, { k: 'tara', l: 'Tara (t)', t: 'n' }, { k: 'temp', l: 'Temperatura (°C)', t: 'n' }],
    lc: [['Líquido (t)', (l) => n(l.bruto) - n(l.tara)]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.bruto) - n(l.tara)); return { res: [['Tickets', ls.length, ''], ['Toneladas produzidas no dia', t, 't']], qtd: t, un: 't' } } },
  aplicacao: { nome: 'Aplicação de CBUQ', linhasPapel: 20,
    cab: [{ k: 'densidade', l: 'Densidade (t/m³)', t: 'n', def: 2.375 }, { k: 'esp_projeto', l: 'Espessura de projeto (cm)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (cm)', t: 'n', def: 0.5 }],
    lin: [{ k: 'ticket', l: 'Ticket' }, { k: 'placa', l: 'Placa' }, { k: 'peso', l: 'Peso (t)', t: 'n' }, ...E, { k: 'largura', l: 'Largura (m)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const t = soma(ls, (l) => n(l.peso)), a = soma(ls, (l) => ext(l) * n(l.largura)); const esp = a && n(c.densidade) ? t / a / n(c.densidade) * 100 : 0; const fora = n(c.esp_projeto) && esp && Math.abs(esp - n(c.esp_projeto)) > n(c.tolerancia)
      return { res: [['Toneladas aplicadas', t, 't'], ['Área aplicada', a, 'm²'], ['Espessura média', esp, 'cm']], qtd: t, un: 't', alerta: fora ? `Espessura média de ${num(esp)} cm fora da tolerância (projeto ${num(c.esp_projeto)} ± ${num(c.tolerancia)} cm).` : null } } },
  taxas: { nome: 'Taxas por bandeja (ligante ou agregado)', linhasPapel: 15,
    cab: [{ k: 'material', l: 'Material' }, { k: 'taxa_projeto', l: 'Taxa de projeto (kg/m²)', t: 'n' }, { k: 'tolerancia', l: 'Tolerância (kg/m²)', t: 'n' }],
    lin: [{ k: 'local', l: 'Estaca / local' }, { k: 'bruto', l: 'Peso bruto (kg)', t: 'n' }, { k: 'bandeja', l: 'Peso da bandeja (kg)', t: 'n' }, { k: 'area', l: 'Área da bandeja (m²)', t: 'n' }],
    lc: [['Taxa (kg/m²)', (l) => (n(l.area) ? (n(l.bruto) - n(l.bandeja)) / n(l.area) : 0)]],
    calc: (c, ls) => { const tx = ls.filter((l) => n(l.area)).map((l) => (n(l.bruto) - n(l.bandeja)) / n(l.area)); const m = tx.length ? soma(tx, (x) => x) / tx.length : 0; const fora = n(c.taxa_projeto) && m && n(c.tolerancia) && Math.abs(m - n(c.taxa_projeto)) > n(c.tolerancia)
      return { res: [['Determinações', tx.length, ''], ['Taxa média', m, 'kg/m²'], ['Diferença para o projeto', n(c.taxa_projeto) ? m - n(c.taxa_projeto) : 0, 'kg/m²']], qtd: null, alerta: fora ? `Taxa média de ${num(m)} kg/m² fora da tolerância do projeto (${num(c.taxa_projeto)} ± ${num(c.tolerancia)}).` : null } } },
  tsd: { nome: 'TSD / TSS', linhasPapel: 15, cab: [{ k: 'taxa_brita', l: 'Taxa de brita de projeto (kg/m²)', t: 'n' }, { k: 'taxa_emulsao', l: 'Taxa de emulsão de projeto (L/m²)', t: 'n' }],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'b0', l: 'Brita B0 (kg)', t: 'n' }, { k: 'b1', l: 'Brita B1 (kg)', t: 'n' }, { k: 'e1', l: 'Emulsão 1º banho (L)', t: 'n' }, { k: 'e2', l: 'Emulsão 2º banho (L)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), b = soma(ls, (l) => n(l.b0) + n(l.b1)), e = soma(ls, (l) => n(l.e1) + n(l.e2))
      return { res: [['Área executada', a, 'm²'], ['Brita aplicada', b, 'kg'], ['Taxa de brita no campo', a ? b / a : 0, 'kg/m²'], ['Emulsão aplicada', e, 'L'], ['Taxa de emulsão no campo', a ? e / a : 0, 'L/m²']], qtd: a, un: 'm²' } } },
  bgs: { nome: 'BGS: base e sub-base de brita graduada', linhasPapel: 15, cab: [{ k: 'capacidade', l: 'Capacidade do caminhão (m³)', t: 'n' }],
    lin: [...E, { k: 'lado', l: 'Lado' }, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }],
    lc: [['Volume aplicado (m³)', (l) => ext(l) * n(l.largura) * n(l.espessura)]],
    calc: (c, ls) => { const va = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), vt = soma(ls, (l) => n(l.viagens)) * n(c.capacidade)
      return { res: [['Volume aplicado (ext. × larg. × esp.)', va, 'm³'], ['Volume transportado (viagens × capacidade)', vt, 'm³'], ['Diferença', vt - va, 'm³']], qtd: va, un: 'm³' } } },
  reciclagem: { nome: 'Reciclagem de base', linhasPapel: 15, cab: [],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (m)', t: 'n' }, { k: 'cimento', l: 'Cimento (kg)', t: 'n' }, { k: 'brita', l: 'Brita (t)', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)), v = soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura)), ci = soma(ls, (l) => n(l.cimento))
      return { res: [['Área reciclada', a, 'm²'], ['Volume', v, 'm³'], ['Cimento', ci, 'kg'], ['Consumo de cimento', a ? ci / a : 0, 'kg/m²'], ['Brita', soma(ls, (l) => n(l.brita)), 't']], qtd: a, un: 'm²' } } },
  fresa: { nome: 'Fresagem', linhasPapel: 15, cab: [],
    lin: [...E, { k: 'largura', l: 'Largura (m)', t: 'n' }, { k: 'espessura', l: 'Espessura (cm)', t: 'n' }, { k: 'viagens', l: 'Viagens', t: 'n' }],
    lc: [['Área (m²)', (l) => ext(l) * n(l.largura)]],
    calc: (c, ls) => { const a = soma(ls, (l) => ext(l) * n(l.largura)); return { res: [['Área fresada', a, 'm²'], ['Volume fresado', soma(ls, (l) => ext(l) * n(l.largura) * n(l.espessura) / 100), 'm³'], ['Viagens', soma(ls, (l) => n(l.viagens)), '']], qtd: a, un: 'm²' } } },
  dreno: { nome: 'Drenagem', linhasPapel: 15, cab: [],
    lin: [{ k: 'dispositivo', l: 'Dispositivo (bueiro, sarjeta, dreno)' }, { k: 'diametro', l: 'Diâmetro' }, ...E, { k: 'metros', l: 'Metros', t: 'n', d: 'Em branco: pelas estacas.' }, { k: 'bocas', l: 'Bocas', t: 'n' }],
    lc: [['Metros executados', (l) => n(l.metros) || ext(l)]],
    calc: (c, ls) => { const g = {}; for (const l of ls) g[l.dispositivo || '—'] = (g[l.dispositivo || '—'] || 0) + (n(l.metros) || ext(l)); const t = soma(Object.values(g), (x) => x)
      return { res: [...Object.entries(g).map(([k, v]) => [k, v, 'm']), ['Total', t, 'm'], ['Bocas', soma(ls, (l) => n(l.bocas)), 'un']], qtd: t, un: 'm' } } },
  conserva: { nome: 'Limpeza e conserva', linhasPapel: 15, cab: [],
    lin: [{ k: 'servico', l: 'Serviço (roçada, limpeza, tapa-buraco)' }, { k: 'km_ini', l: 'Km inicial', t: 'n' }, { k: 'km_fim', l: 'Km final', t: 'n' }, { k: 'quantidade', l: 'Quantidade', t: 'n' }, { k: 'unidade', l: 'Unidade' }],
    calc: (c, ls) => { const g = {}; for (const l of ls) { const k = `${l.servico || '—'} (${l.unidade || 'un'})`; g[k] = (g[k] || 0) + n(l.quantidade) } const us = [...new Set(ls.map((l) => l.unidade || 'un'))]
      return { res: Object.entries(g).map(([k, v]) => [k, v, '']), qtd: us.length === 1 ? soma(ls, (l) => n(l.quantidade)) : null, un: us[0] } } },
  topografia: { nome: 'Topografia: locação e nivelamento', linhasPapel: 15, cab: [],
    lin: [...E, { k: 'cota', l: 'Cota', t: 'n' }, { k: 'liberado', l: 'Serviço liberado' }],
    calc: (c, ls) => ({ res: [['Trechos liberados', ls.filter((l) => l.liberado).length, ''], ['Extensão liberada', soma(ls, ext), 'm']], qtd: null }) },
  diario_eh: { nome: 'Diário de equipamentos (hora a hora)', linhasPapel: 20, cab: [],
    lin: [{ k: 'equipamento', l: 'Equipamento' }, { k: 'inicio', l: 'Início', t: 'h' }, { k: 'fim', l: 'Fim', t: 'h' }, { k: 'situacao', l: 'Situação', op: ['Trabalhando', 'Parado'] }, { k: 'motivo', l: 'Motivo da parada' }],
    lc: [['Horas', (l) => horas(l.inicio, l.fim)]],
    calc: (c, ls) => { const p = soma(ls.filter((l) => l.situacao !== 'Parado'), (l) => horas(l.inicio, l.fim)), x = soma(ls.filter((l) => l.situacao === 'Parado'), (l) => horas(l.inicio, l.fim))
      return { res: [['Horas produtivas', p, 'h'], ['Horas paradas', x, 'h'], ['Aproveitamento', p + x ? p / (p + x) * 100 : 0, '%']], qtd: null } } },
}

// folha em branco para o apontador, já com obra, serviço, data e frente preenchidos
function imprimirEmBranco(tipo, f, obra) {
  const T = TIPOS[tipo]; const esc = (s) => String(s ?? '').replace(/[&<>]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' }[c]))
  const cab = [['Obra', `${obra.codigo} · ${obra.nome}`], ['Data', dataBR(f.data)], ['Serviço', f.servico], ['Frente / equipe', f.frente || ''], ...T.cab.map((c) => [c.l, f.cabecalho?.[c.k] ?? ''])]
  const html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${esc(T.nome)}</title><style>
    body{font:12px Arial,sans-serif;margin:18px;color:#000} h1{font-size:16px;margin:0 0 2px} .sub{margin:0 0 10px}
    .cab{display:grid;grid-template-columns:repeat(3,1fr);gap:4px 14px;margin-bottom:10px} .cab div{border-bottom:1px solid #000;padding:3px 0;min-height:18px} .cab b{font-weight:600}
    table{width:100%;border-collapse:collapse} th,td{border:1px solid #000;padding:4px;height:22px} th{background:#eee;font-size:11px} td.n{width:26px;text-align:center}
    .ass{display:grid;grid-template-columns:repeat(3,1fr);gap:30px;margin-top:38px;text-align:center} .ass div{border-top:1px solid #000;padding-top:4px} @media print{button{display:none}}
  </style></head><body><h1>EAR · DAS Engenharia · ${esc(T.nome)}</h1><p class="sub">Ficha do apontador. Entregar ao controller no fim do expediente.</p>
  <div class="cab">${cab.map(([l, v]) => `<div><b>${esc(l)}:</b> ${esc(v)}</div>`).join('')}</div>
  <table><thead><tr><th>Nº</th>${T.lin.map((c) => `<th>${esc(c.l)}</th>`).join('')}<th>Visto</th></tr></thead><tbody>
  ${Array.from({ length: T.linhasPapel }, (_, i) => `<tr><td class="n">${i + 1}</td>${T.lin.map(() => '<td></td>').join('')}<td></td></tr>`).join('')}</tbody></table>
  <p>Observações (chuva, parada, retrabalho, motivo de baixa produção): ____________________________________________________________</p>
  <div class="ass"><div>Apontador</div><div>Encarregado</div><div>Controller (conferência)</div></div><script>window.onload=()=>window.print()</script></body></html>`
  const w = window.open('', '_blank'); if (!w) return avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.')
  w.document.write(html); w.document.close()
}

function Editor({ id, itens, onClose }) {
  const { obra } = useApp()
  const [f, setF] = useState(null); const [ls, setLs] = useState([]); const [ids, setIds] = useState([]); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false); const [sujo, setSujo] = useState(false)
  const carregar = async () => { const [fi, li] = await Promise.all([q(sb.from('fichas').select('*').eq('id', id).single()), q(sb.from('ficha_linhas').select('*').eq('ficha_id', id).order('ordem'))])
    setF(fi); setLs(li.length ? li.map((l) => ({ ...l.dados })) : [{}]); setIds(li.map((l) => l.id)); setSujo(false) }
  useEffect(() => { carregar().catch((e) => setErr(e.message)) /* eslint-disable-next-line */ }, [id])
  if (!f) return <Modal titulo="Ficha" onClose={() => onClose(false)}>{err ? <Erro msg={err} /> : <Carregando />}</Modal>
  const T = TIPOS[f.tipo]; const edita = !f.conferida
  const validas = ls.filter((l) => Object.values(l).some((v) => v !== '' && v != null))
  const r = T.calc(f.cabecalho || {}, validas)
  const setL = (i, k, v) => { setLs(ls.map((l, j) => (j === i ? { ...l, [k]: v } : l))); setSujo(true) }
  const setCab = (k, v) => { setF({ ...f, cabecalho: { ...f.cabecalho, [k]: v } }); setSujo(true) }
  const salvar = async () => {
    await q(sb.from('fichas').update({ cabecalho: f.cabecalho, frente: f.frente || null, item_id: f.item_id || null }).eq('id', id))
    // grava as linhas novas antes de apagar as antigas, para nunca ficar sem nada se a conexão cair no meio
    const novas = validas.length ? await q(sb.from('ficha_linhas').insert(validas.map((d, i) => ({ ficha_id: id, ordem: i + 1, dados: d }))).select('id')) : []
    if (ids.length) await q(sb.from('ficha_linhas').delete().in('id', ids))
    setIds(novas.map((x) => x.id)); setSujo(false)
  }
  const acao = async (conferir) => { if (ocupado) return
    setErr(null); setOcupado(true)
    try { if (edita) await salvar()
      if (conferir) { const semProd = r.qtd == null
        if (!(await confirmar(semProd ? 'Esta ficha é só de controle: será marcada como conferida, sem lançamento na produção.' : `Serão lançados ${num(r.qtd, 4)} ${r.un} na produção de ${dataBR(f.data)}, serviço ${f.servico}.`, { titulo: 'Conferir ficha', ok: semProd ? 'Marcar como conferida' : 'Conferir e lançar na produção' }))) return
        await q(sb.rpc('ficha_conferir', { p_id: id, p_qtd: semProd ? 0 : Math.round(r.qtd * 10000) / 10000, p_unidade: r.un || 'un', p_obs: `Ficha do apontador: ${T.nome}` })); avisar('Ficha conferida.', 'ok'); await carregar() }
      else avisar('Ficha salva.', 'ok') } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  const reabrir = async () => (await confirmar('A conferência será reaberta e o lançamento desta ficha sai da produção.', { titulo: 'Reabrir conferência', ok: 'Reabrir' })) && tentar(() => q(sb.rpc('ficha_reabrir', { p_id: id })), carregar)
  const excluir = async () => (await confirmar('Esta ficha será excluída.', { titulo: 'Excluir ficha', ok: 'Excluir', perigo: true })) && tentar(() => q(sb.from('fichas').delete().eq('id', id)), () => onClose(true))
  const tipoInput = (c) => (c.t === 'n' ? 'number' : c.t === 'h' ? 'time' : 'text')

  return (
    <Modal titulo={`${T.nome} · ${dataBR(f.data)}`} onClose={() => onClose(true)} largo>
      <div className="linha"><Selo tom={f.conferida ? 'ok' : 'alerta'}>{f.conferida ? `Conferida por ${f.conferida_por}` : 'Em digitação'}</Selo><span>{f.servico}</span>{f.producao_id && <Selo tom="azul">lançada na produção</Selo>}
        <button className="sec" onClick={() => imprimirEmBranco(f.tipo, f, obra)}>Imprimir ficha em branco</button></div>
      <div className="form">
        <label><span>Frente / equipe</span><input disabled={!edita} value={f.frente || ''} onChange={(e) => { setF({ ...f, frente: e.target.value }); setSujo(true) }} /></label>
        <label><span>Item do contrato</span><select disabled={!edita} value={f.item_id || ''} onChange={(e) => { setF({ ...f, item_id: e.target.value }); setSujo(true) }}><option value="">—</option>{itens.map((i) => <option key={i.id} value={i.id}>{i.codigo} · {i.descricao}</option>)}</select></label>
        {T.cab.map((c) => <label key={c.k}><span>{c.l}</span><input type={tipoInput(c)} step="any" disabled={!edita} value={f.cabecalho?.[c.k] ?? ''} onChange={(e) => setCab(c.k, e.target.value)} />{c.d && <small>{c.d}</small>}</label>)}
      </div>
      <div className="rolagem"><table className="ficha">
        <thead><tr><th>Nº</th>{T.lin.map((c) => <th key={c.k}>{c.l}</th>)}{(T.lc || []).map(([l]) => <th key={l} className="dir">{l}</th>)}<th /></tr></thead>
        <tbody>{ls.map((l, i) => <tr key={i}><td>{i + 1}</td>
          {T.lin.map((c, j) => <td key={c.k}>{c.op
            ? <select disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${c.l} linha ${i + 1}`}><option value="">—</option>{c.op.map((o) => <option key={o}>{o}</option>)}</select>
            : <input type={tipoInput(c)} step="any" disabled={!edita} value={l[c.k] ?? ''} onChange={(e) => setL(i, c.k, e.target.value)} aria-label={`${c.l} linha ${i + 1}`} style={{ textAlign: c.t === 'n' ? 'right' : 'left' }}
              onKeyDown={(e) => { if (e.key === 'Enter' && i === ls.length - 1 && j === T.lin.length - 1) { e.preventDefault(); setLs([...ls, {}]) } }} />}</td>)}
          {(T.lc || []).map(([lb, fn]) => <td key={lb} className="dir">{num(fn(l), 3)}</td>)}
          <td>{edita && ls.length > 1 && <button className="link perigo" aria-label={'Remover linha ' + (i + 1)} onClick={() => { setLs(ls.filter((_, j) => j !== i)); setSujo(true) }}>✕</button>}</td></tr>)}</tbody>
      </table></div>
      {edita && <div><button className="sec" onClick={() => setLs([...ls, {}])}>+ Linha</button> <small className="nota">Enter no último campo abre a próxima linha.</small></div>}
      <div className="cartoes">{r.res.map(([l, v, u]) => <div className="kpi" key={l}><span>{l}</span><b>{num(v, 3)}</b><small>{u}</small></div>)}</div>
      {r.alerta && <p className="erro">{r.alerta}</p>}
      <Erro msg={err} />
      <div className="form-acoes">
        {edita ? <><button className="link perigo" onClick={excluir}>Excluir ficha</button><button className="sec" disabled={ocupado} onClick={() => acao(false)}>{sujo ? 'Salvar' : 'Salvo'}</button>
          <button disabled={ocupado || !validas.length} onClick={() => acao(true)}>{r.qtd == null ? 'Marcar como conferida' : 'Conferir e lançar na produção'}</button></>
          : <button className="sec" onClick={reabrir}>Reabrir conferência</button>}</div>
    </Modal>
  )
}

export default function Fichas() {
  const { obra, servicos } = useApp()
  const [ed, setEd] = useState(null); const [filtro, setFiltro] = useState('')
  const { dados, erro, recarregar } = useDados(async () => {
    const [fichas, itens] = await Promise.all([q(sb.from('fichas').select('*, ficha_linhas(dados)').eq('obra_id', obra.id).order('data', { ascending: false }).limit(400)), q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo'))])
    return { fichas, itens }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const nova = async (soImprimir) => { const r = await perguntar(soImprimir ? 'Imprimir ficha em branco' : 'Nova ficha', [{ k: 'tipo', label: 'Ficha', req: true, options: Object.entries(TIPOS).map(([v, t]) => ({ v, l: t.nome })) }, { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO() },
      { k: 'servico', label: 'Serviço', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) }, { k: 'frente', label: 'Frente / equipe' }], { msg: soImprimir ? 'A folha sai com obra, serviço, data e frente já preenchidos, na mesma ordem de colunas da tela de digitação.' : 'Digite na mesma ordem do papel. Ao conferir, a quantidade do dia vai para a produção.', ok: soImprimir ? 'Imprimir' : 'Abrir ficha' })
    if (!r) return
    if (soImprimir) return imprimirEmBranco(r.tipo, { data: r.data, servico: r.servico, frente: r.frente, cabecalho: {} }, obra)
    const cab = Object.fromEntries(TIPOS[r.tipo].cab.filter((c) => c.def != null).map((c) => [c.k, c.def]))
    tentar(async () => setEd((await q(sb.from('fichas').insert({ obra_id: obra.id, tipo: r.tipo, data: r.data, servico: r.servico, frente: r.frente || null, cabecalho: cab }).select().single())).id), recarregar) }
  const lista = dados.fichas.filter((f) => !filtro || f.tipo === filtro)
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Fichas do apontador de {obra.codigo}</h3>
        <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Tipo de ficha"><option value="">Todas as fichas</option>{Object.entries(TIPOS).map(([v, t]) => <option key={v} value={v}>{t.nome}</option>)}</select>
        <button className="sec" onClick={() => nova(true)}>Imprimir ficha em branco</button><button onClick={() => nova(false)}>+ Nova ficha</button></div>
      <p className="nota">O apontador preenche em papel no campo e entrega no fim do dia; o controller digita aqui no mesmo dia. Cada ficha calcula o seu resumo (volume, momento de transporte, toneladas, espessura, taxa) e, ao ser conferida, lança a quantidade na produção diária.</p>
      <div className="rolagem"><table>
        <thead><tr><th>Data</th><th>Ficha</th><th>Serviço</th><th>Frente</th><th className="dir">Linhas</th><th>Resumo</th><th>Situação</th><th>Digitada por</th><th /></tr></thead>
        <tbody>{lista.map((f) => { const T = TIPOS[f.tipo]; const r = T ? T.calc(f.cabecalho || {}, f.ficha_linhas.map((l) => l.dados)) : { res: [] }
          return <tr key={f.id} className="clicavel" onClick={() => setEd(f.id)}><td>{dataBR(f.data)}</td><td>{T?.nome || f.tipo}</td><td>{f.servico}</td><td>{f.frente || '—'}</td><td className="dir">{f.ficha_linhas.length}</td>
            <td>{r.res.slice(-2).map(([l, v, u]) => `${l}: ${num(v, 2)} ${u}`).join(' · ')}{r.alerta && <> <Selo tom="ruim">fora da tolerância</Selo></>}</td>
            <td><Selo tom={f.conferida ? 'ok' : 'alerta'}>{f.conferida ? 'Conferida' : 'Em digitação'}</Selo></td><td>{f.criado_por}</td><td className="acoes">Abrir</td></tr> })}
          {!lista.length && <tr><td colSpan="9" className="vazio">Nenhuma ficha digitada.</td></tr>}</tbody>
      </table></div>
      {ed && <Editor id={ed} itens={dados.itens} onClose={() => { setEd(null); recarregar() }} />}
    </section>
  )
}
