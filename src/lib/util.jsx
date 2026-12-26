import { useEffect, useState, useCallback, Component } from 'react'

export const brl = (v) => (v == null || v === '' ? '—' : Number(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }))
export const num = (v, d = 2) => (v == null || v === '' ? '—' : Number(v).toLocaleString('pt-BR', { minimumFractionDigits: 0, maximumFractionDigits: d }))
export const pct = (v) => (v == null || !isFinite(v) ? '—' : Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 1 }) + '%')
export const dataBR = (d) => (d ? String(d).slice(0, 10).split('-').reverse().join('/') : '—')
export const dataHora = (d) => (d ? new Date(d).toLocaleString('pt-BR') : '—')
export const MESES = ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun', 'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez']
export const mesBR = (c) => (c ? `${MESES[Number(String(c).slice(5, 7)) - 1]}/${String(c).slice(0, 4)}` : '—')
// data de hoje no fuso de quem digita (o ISO direto é UTC: depois das 21h de Brasília já daria o dia seguinte)
export const hojeISO = () => { const d = new Date(); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10) }
// mês anterior ao de hoje (AAAA-MM), também no fuso de quem digita
export const mesAnteriorISO = () => { const [a, m] = hojeISO().split('-').map(Number); return m === 1 ? `${a - 1}-12` : `${a}-${String(m - 1).padStart(2, '0')}` }
// senha forte: a mesma regra na criação da conta, na troca e na redefinição
export const senhaFraca = (s) => (String(s || '').length < 10 || !/[A-Za-zÀ-ÿ]/.test(s) || !/\d/.test(s) ? 'A senha precisa ter ao menos 10 caracteres, com letras e números.' : null)
export const fimDoMes = (comp) => { const [a, m] = comp.split('-').map(Number); return new Date(Date.UTC(a, m, 0)).toISOString().slice(0, 10) }
export const soma = (arr, f) => arr.reduce((s, x) => s + (Number(f(x)) || 0), 0)

export const PERFIS = {
  pendente: 'Pendente (sem acesso)', diretor: 'Diretor', engenheiro: 'Engenheiro', controller: 'Controller',
  adm: 'ADM da obra', adm_equip: 'ADM de equipamentos', financeiro: 'Financeiro', dp: 'Coordenador de DP', apontador: 'Apontador',
}
export const STATUS_COMPRA = {
  rascunho: 'Rascunho', aguardando_engenheiro: 'Aguardando engenheiro', aguardando_diretor: 'Aguardando diretor',
  devolvida: 'Devolvida', aprovada: 'Aprovada', programada: 'Programada', paga: 'Paga', cancelada: 'Cancelada',
}

// carrega dados e recarrega sob demanda
// Quando qualquer tela grava alguma coisa, as listas já carregadas (fornecedores, equipamentos, depósitos…) são relidas,
// para o que acabou de ser cadastrado aparecer nos outros formulários sem recarregar a página.
const ouvMud = new Set(); let tMud
export const avisarMudanca = () => { clearTimeout(tMud); tMud = setTimeout(() => ouvMud.forEach((f) => f()), 150) }

export function useDados(fn, deps = []) {
  const [dados, setDados] = useState(null)
  const [erro, setErro] = useState(null)
  const [n, setN] = useState(0)
  const recarregar = useCallback(() => setN((x) => x + 1), [])
  useEffect(() => { ouvMud.add(recarregar); return () => { ouvMud.delete(recarregar) } }, [recarregar])
  useEffect(() => {
    let vivo = true
    setErro(null)
    Promise.resolve().then(fn).then((d) => vivo && setDados(d)).catch((e) => vivo && setErro(e.message))
    return () => { vivo = false }
    // eslint-disable-next-line
  }, [...deps, n])
  return { dados, erro, recarregar }
}

export function Erro({ msg }) { return msg ? <div className="erro" role="alert">{msg}</div> : null }

export function Modal({ titulo, onClose, children, largo }) {
  useEffect(() => {
    const f = (e) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', f); return () => window.removeEventListener('keydown', f)
  }, [onClose])
  return (
    <div className="modal-fundo" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className={'modal' + (largo ? ' largo' : '')} role="dialog" aria-modal="true" aria-label={titulo}>
        <div className="modal-topo"><h3>{titulo}</h3><button className="link" onClick={onClose} aria-label="Fechar">✕</button></div>
        {children}
      </div>
    </div>
  )
}

export function Selo({ children, tom = '' }) { return <span className={'selo ' + tom}>{children}</span> }

// avisos flutuantes (substituem alert): avisar('texto', 'erro' | 'ok' | 'info')
const ouvintes = new Set()
export const avisar = (msg, tom = 'erro') => ouvintes.forEach((f) => f({ msg: String(msg), tom, id: Date.now() + Math.random() }))
export function Avisos() {
  const [lista, setLista] = useState([])
  useEffect(() => {
    const f = (a) => { setLista((l) => [...l.slice(-3), a]); setTimeout(() => setLista((l) => l.filter((x) => x.id !== a.id)), a.tom === 'erro' ? 9000 : 4500) }
    ouvintes.add(f); return () => ouvintes.delete(f)
  }, [])
  return (
    <div className="avisos" aria-live="polite">
      {lista.map((a) => <div key={a.id} className={'aviso-flutuante ' + a.tom} role={a.tom === 'erro' ? 'alert' : 'status'}>
        <span>{a.msg}</span><button className="link" aria-label="Fechar aviso" onClick={() => setLista((l) => l.filter((x) => x.id !== a.id))}>✕</button></div>)}
    </div>
  )
}

export function Carregando({ texto = 'Carregando…' }) { return <div className="carregando" role="status"><i />{texto}</div> }

// executa uma ação de botão; erro vira aviso na tela, sucesso chama "depois"
export async function tentar(fn, depois, okMsg) {
  try { await fn(); okMsg && avisar(okMsg, 'ok'); depois && depois(); avisarMudanca() }
  catch (e) { avisar(/Failed to fetch|NetworkError|Load failed/i.test(e.message) ? 'Sem conexão com o servidor. Verifique a internet e tente de novo; nada foi gravado.' : e.message) }
}

// impede que um erro inesperado numa tela derrube o sistema inteiro
export class Limite extends Component {
  state = { erro: null }
  static getDerivedStateFromError(erro) { return { erro } }
  componentDidUpdate(ant) { if (ant.chave !== this.props.chave && this.state.erro) this.setState({ erro: null }) }
  render() {
    if (!this.state.erro) return this.props.children
    return <div className="bloco"><h3>Esta tela encontrou um erro</h3><p className="erro">{String(this.state.erro.message || this.state.erro)}</p>
      <p className="nota">Os dados já gravados não foram afetados. Tente recarregar; se o erro continuar, informe a mensagem acima ao suporte.</p>
      <div className="linha"><button onClick={() => this.setState({ erro: null })}>Tentar de novo</button><button className="sec" onClick={() => location.reload()}>Recarregar a página</button></div></div>
  }
}

// ---------- janelas próprias de confirmação e de pergunta (no lugar de confirm/prompt do navegador)
let abrirDialogo = null
// confirmar('texto', { titulo, ok: 'Excluir', perigo: true }) → Promise<boolean>
export const confirmar = (msg, o = {}) => new Promise((res) => (abrirDialogo ? abrirDialogo({ msg, campos: [], ...o, res }) : res(window.confirm(msg))))
// perguntar('Título', [{ k, label, type: 'text' | 'textarea' | 'date', req, def }], { msg, ok }) → Promise<objeto | null>
export const perguntar = (titulo, campos, o = {}) => new Promise((res) => (abrirDialogo ? abrirDialogo({ titulo, campos, ...o, res }) : res(null)))

export function Dialogos() {
  const [d, setD] = useState(null)
  const [v, setV] = useState({})
  useEffect(() => {
    abrirDialogo = (x) => { setV(Object.fromEntries(x.campos.map((c) => [c.k, c.def ?? '']))); setD(x) }
    return () => { abrirDialogo = null }
  }, [])
  const fechar = useCallback((r) => { setD((x) => { x && x.res(r); return null }) }, [])
  useEffect(() => {
    if (!d) return
    const f = (e) => { if (e.key === 'Escape') { e.stopImmediatePropagation(); fechar(d.campos.length ? null : false) } }
    window.addEventListener('keydown', f, true); return () => window.removeEventListener('keydown', f, true)
  }, [d, fechar])
  if (!d) return null
  const cancelar = () => fechar(d.campos.length ? null : false)
  const enviar = (e) => { e.preventDefault(); fechar(d.campos.length ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, typeof x === 'string' ? x.trim() : x])) : true) }
  return (
    <div className="modal-fundo dialogo-fundo" onMouseDown={(e) => e.target === e.currentTarget && cancelar()}>
      <form className={'modal dialogo' + (d.perigo ? ' perigo' : '')} role="alertdialog" aria-modal="true" aria-label={d.titulo || 'Confirmação'} onSubmit={enviar}>
        <div className="modal-topo"><h3>{d.titulo || 'Confirmar'}</h3><button type="button" className="link" onClick={cancelar} aria-label="Fechar">✕</button></div>
        {d.msg && <p className="dialogo-msg">{d.msg}</p>}
        {d.campos.length > 0 && <div className="form" style={{ gridTemplateColumns: '1fr' }}>
          {d.campos.map((c, i) => <label key={c.k}><span>{c.label}{c.req && ' *'}</span>
            {c.options
              ? <select autoFocus={i === 0} required={c.req} value={v[c.k]} onChange={(e) => setV({ ...v, [c.k]: e.target.value })}><option value="">—</option>{c.options.map((o) => <option key={o.v} value={o.v}>{o.l}</option>)}</select>
              : c.type === 'textarea'
              ? <textarea autoFocus={i === 0} required={c.req} value={v[c.k]} onChange={(e) => setV({ ...v, [c.k]: e.target.value })} />
              : <input autoFocus={i === 0} type={c.type || 'text'} step="any" required={c.req} value={v[c.k]} onChange={(e) => setV({ ...v, [c.k]: e.target.value })} />}
            {c.dica && <small>{c.dica}</small>}</label>)}
        </div>}
        <div className="form-acoes"><button type="button" className="sec" onClick={cancelar}>{d.cancelar || 'Cancelar'}</button>
          <button type="submit" className={'confirma' + (d.perigo ? ' perigo' : '')} autoFocus={!d.campos.length}>{d.ok || 'Confirmar'}</button></div>
      </form>
    </div>
  )
}

// exporta linhas para CSV (separador ponto e vírgula e vírgula decimal, como o Excel em português espera)
export function baixarCSV(nome, cabecalho, linhas) {
  const cel = (v) => { if (v == null) return ''; const s = typeof v === 'number' ? String(v).replace('.', ',') : String(v); return /[";\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s }
  const txt = '﻿' + [cabecalho, ...linhas].map((l) => l.map(cel).join(';')).join('\r\n')
  const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([txt], { type: 'text/csv;charset=utf-8' })); a.download = nome
  document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 2000)
}
