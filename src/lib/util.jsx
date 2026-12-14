import { useEffect, useState, useCallback, Component } from 'react'

export const brl = (v) => (v == null || v === '' ? '—' : Number(v).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' }))
export const num = (v, d = 2) => (v == null || v === '' ? '—' : Number(v).toLocaleString('pt-BR', { minimumFractionDigits: 0, maximumFractionDigits: d }))
export const pct = (v) => (v == null || !isFinite(v) ? '—' : Number(v).toLocaleString('pt-BR', { maximumFractionDigits: 1 }) + '%')
export const dataBR = (d) => (d ? String(d).slice(0, 10).split('-').reverse().join('/') : '—')
export const dataHora = (d) => (d ? new Date(d).toLocaleString('pt-BR') : '—')
export const MESES = ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun', 'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez']
export const mesBR = (c) => (c ? `${MESES[Number(String(c).slice(5, 7)) - 1]}/${String(c).slice(0, 4)}` : '—')
export const hojeISO = () => new Date().toISOString().slice(0, 10)
export const fimDoMes = (comp) => { const [a, m] = comp.split('-').map(Number); return new Date(Date.UTC(a, m, 0)).toISOString().slice(0, 10) }
export const soma = (arr, f) => arr.reduce((s, x) => s + (Number(f(x)) || 0), 0)

export const PERFIS = {
  pendente: 'Pendente (sem acesso)', diretor: 'Diretor', engenheiro: 'Engenheiro', controller: 'Controller',
  adm: 'ADM da obra', adm_equip: 'ADM de equipamentos', financeiro: 'Financeiro', dp: 'Coordenador de DP',
}
export const STATUS_COMPRA = {
  rascunho: 'Rascunho', aguardando_engenheiro: 'Aguardando engenheiro', aguardando_diretor: 'Aguardando diretor',
  devolvida: 'Devolvida', aprovada: 'Aprovada', programada: 'Programada', paga: 'Paga', cancelada: 'Cancelada',
}

// carrega dados e recarrega sob demanda
export function useDados(fn, deps = []) {
  const [dados, setDados] = useState(null)
  const [erro, setErro] = useState(null)
  const [n, setN] = useState(0)
  const recarregar = useCallback(() => setN((x) => x + 1), [])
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
  try { await fn(); okMsg && avisar(okMsg, 'ok'); depois && depois() }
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
