import { useEffect, useState, useCallback } from 'react'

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

// executa uma ação mostrando o erro em alert (ações pontuais de botão)
export async function tentar(fn, depois) {
  try { await fn(); depois && depois() } catch (e) { alert(e.message) }
}
