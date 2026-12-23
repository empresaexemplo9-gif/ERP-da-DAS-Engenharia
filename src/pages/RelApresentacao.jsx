import { useEffect, useRef, useState } from 'react'
import { num, pct, dataBR } from '../lib/util'
import { SIT_PROD, PEND, Medidor, gruposDe, corAvanco } from './Relatorios'

// Modo apresentação: poucos indicadores por tela, letras grandes, setas do teclado para avançar e Esc para sair
export default function Apresentacao({ obra, periodoTxt, filtrosTxt, prod, painel, eq, av, grupo, onClose }) {
  const [i, setI] = useState(0); const raiz = useRef(null)
  const D = painel.dias, F = painel.frota
  const servs = prod.filter((l) => Number(l.no_periodo) || (l.projeto != null && Number(l.acumulado))).slice(0, 8)
  const telas = [{ t: 'Resumo do período', c: <div className="ap-grade">
    <Num r="Dias trabalhados" v={D.trabalhados + D.parciais} s={`de ${D.corridos} corridos`} />
    <Num r="Dias impraticáveis" v={D.impraticaveis} s={`${num(D.chuva_mm, 1)} mm de chuva`} />
    <Num r="Disponibilidade mecânica" v={F.disponibilidade == null ? '—' : pct(F.disponibilidade)} s={`${num(F.parada_mecanica, 1)} h de parada mecânica`} />
    <Num r="Utilização dos equipamentos" v={F.utilizacao == null ? '—' : pct(F.utilizacao)} s={`${num(F.horas_trab, 0)} h trabalhadas`} /></div> }]
  for (const l of servs) { const p = l.projeto > 0 ? l.acumulado / l.projeto * 100 : null; const s = SIT_PROD[l.situacao] || ['', '']
    telas.push({ t: l.nome || l.servico, c: <>
      <div className="ap-heroi"><span>Executado no período</span><b>{num(l.no_periodo)} <small>{l.unidade}</small></b></div>
      {p != null && <div className="ap-medidor"><Medidor v={Number(l.acumulado)} total={Number(l.projeto)} /><span><b>{pct(p)}</b> do projeto · {num(l.acumulado)} de {num(l.projeto)} {l.unidade}</span></div>}
      <div className="ap-grade tres">
        <Num r="Saldo a executar" v={l.saldo == null ? '—' : num(l.saldo)} s={l.saldo == null ? 'sem quantidade de projeto' : l.unidade} />
        <Num r="Média por dia trabalhado" v={l.media_trabalhado == null ? '—' : num(l.media_trabalhado)} s={`${l.unidade} · por dia corrido ${num(l.media_corrido)}`} />
        <Num r="Previsão de término" v={l.previsao ? dataBR(l.previsao) : l.situacao === 'concluido' ? 'Concluído' : '—'} s={s[0]} tom={s[1]} /></div></> }) }
  if (eq && eq.length) { const top = [...eq].sort((a, b) => Number(b.parada_mecanica) - Number(a.parada_mecanica)).filter((e) => Number(e.parada_mecanica) > 0).slice(0, 3)
    telas.push({ t: 'Equipamentos', c: <><div className="ap-grade tres">
      <Num r="Disponibilidade mecânica" v={F.disponibilidade == null ? '—' : pct(F.disponibilidade)} s={`${F.equipamentos} equipamentos apontados`} />
      <Num r="Utilização" v={F.utilizacao == null ? '—' : pct(F.utilizacao)} s={`${num(F.horas_trab, 0)} h trabalhadas`} />
      <Num r="Combustível" v={num(F.litros, 0) + ' L'} s="abastecido no período" /></div>
      {top.length > 0 && <p className="ap-linha">Maiores paradas mecânicas: {top.map((e) => `${e.codigo} (${num(e.parada_mecanica, 1)} h)`).join(' · ')}</p>}</> }) }
  if (av && av.length) { const { grupos, servs: sv } = gruposDe(av, obra, grupo); const fl = av.filter((c) => c.mat_sit === 'excesso' || c.mat_sit === 'falta')
    const cols = sv.slice(0, 6)
    telas.push({ t: 'Avanço físico por estacas', c: <><div className="ap-faixas">{cols.map((s) => { const feitos = grupos.filter((g) => (g.c[s.servico]?.pct || 0) >= 99.95).length
      return <div key={s.servico} className="ap-faixa"><span className="nome">{s.nome}</span><span className="tira" role="img" aria-label={`${feitos} de ${grupos.length} grupos concluídos`}>{grupos.map((g) => <i key={g.ini} title={`Estacas ${num(g.ini, 0)} a ${num(g.fim, 0)}: ${num(g.c[s.servico]?.pct || 0, 0)}%`} style={{ background: corAvanco(g.c[s.servico]?.pct) || undefined }} />)}</span>
        <span className="tot"><b>{feitos}</b> de {grupos.length}</span></div> })}</div>
      <p className="ap-linha">Cada bloco é um grupo de estacas, do início ao fim da obra; quanto mais escuro, mais avançado. À direita, os grupos concluídos.{fl.length ? ` ${fl.length} grupo(s) com excesso ou falta de material.` : ' Nenhum grupo com excesso ou falta de material.'}</p></> }) }
  const ps = PEND.filter(([k]) => painel.pendencias[k] > 0)
  telas.push({ t: 'Pendências a revisar', c: ps.length ? <div className={'ap-grade' + (ps.length === 3 ? ' tres' : '')}>{ps.slice(0, 6).map(([k, l]) => <Num key={k} r={l} v={painel.pendencias[k]} tom="alerta" />)}</div> : <div className="ap-heroi"><span>Nenhuma pendência no período</span><b>0</b></div> })
  const total = telas.length; const ir = (d) => setI((x) => Math.max(0, Math.min(total - 1, x + d)))
  useEffect(() => { const k = (e) => { if (e.key === 'Escape') onClose(); else if (['ArrowRight', 'PageDown', ' ', 'Enter'].includes(e.key)) { e.preventDefault(); ir(1) } else if (['ArrowLeft', 'PageUp'].includes(e.key)) { e.preventDefault(); ir(-1) } }
    window.addEventListener('keydown', k); raiz.current?.focus(); const el = raiz.current
    el?.requestFullscreen?.().catch(() => {})
    return () => { window.removeEventListener('keydown', k); if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {}) } }, [total])
  const tela = telas[Math.min(i, total - 1)]
  return (<div className="apres" ref={raiz} tabIndex={-1} role="dialog" aria-modal="true" aria-label="Apresentação do relatório">
    <header><div><b>{obra.codigo}</b>{obra.nome ? ' · ' + obra.nome : ''}</div><div>{periodoTxt}{filtrosTxt ? ' · ' + filtrosTxt : ''}</div></header>
    <main><h1>{tela.t}</h1>{tela.c}</main>
    <footer><button className="sec" onClick={() => ir(-1)} disabled={i === 0}>Anterior</button><span>{i + 1} de {total}</span><button onClick={() => ir(1)} disabled={i >= total - 1}>Próxima</button><span style={{ flex: 1 }} /><button className="sec" onClick={onClose}>Sair (Esc)</button></footer>
  </div>)
}

function Num({ r, v, s, tom }) { return <div className={'ap-num ' + (tom || '')}><span>{r}</span><b>{v}</b>{s && <small>{s}</small>}</div> }
