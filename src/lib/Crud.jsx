import { useState } from 'react'
import { sb, q } from './sb'
import { useDados, Erro, Modal, brl, num, dataBR } from './util'

// Tabela + formulário genéricos. cols: {k, label, type, options, req, hide, fmt, ro, def}
export function Crud({ table, cols, filter = {}, defaults = {}, order = 'id', asc = true, podeEditar = true, podeExcluir = true,
  titulo, pk = 'id', aoMudar, acoes, vazio = 'Nenhum registro.', antesSalvar, limite = 500 }) {
  const { dados, erro, recarregar } = useDados(
    () => q(sb.from(table).select('*').match(filter).order(order, { ascending: asc }).limit(limite)),
    [table, JSON.stringify(filter)])
  const [edit, setEdit] = useState(null)
  const [err, setErr] = useState(null)
  const visiveis = cols.filter((c) => !c.hide)

  const mostrar = (c, r) => {
    const v = r[c.k]
    if (c.fmt) return c.fmt(v, r)
    if (c.type === 'select') return c.options?.find((o) => String(o.v) === String(v))?.l ?? v ?? '—'
    if (c.type === 'money') return brl(v)
    if (c.type === 'number') return num(v, 4)
    if (c.type === 'date') return dataBR(v)
    if (c.type === 'bool') return v ? 'Sim' : 'Não'
    return v ?? '—'
  }

  const salvar = async (e) => {
    e.preventDefault(); setErr(null)
    try {
      let reg = {}
      for (const c of cols) {
        if (c.ro) continue
        let v = edit[c.k]
        if (v === '' || v === undefined) v = null
        if (v != null && (c.type === 'number' || c.type === 'money')) v = Number(v)
        reg[c.k] = v
      }
      if (antesSalvar) reg = antesSalvar(reg)
      if (edit.__novo) await q(sb.from(table).insert({ ...defaults, ...filter, ...reg }))
      else await q(sb.from(table).update(reg).eq(pk, edit[pk]))
      setEdit(null); recarregar(); aoMudar && aoMudar()
    } catch (x) { setErr(x.message) }
  }
  const excluir = async (r) => {
    if (!confirm('Excluir este registro?')) return
    try { await q(sb.from(table).delete().eq(pk, r[pk])); recarregar(); aoMudar && aoMudar() } catch (x) { alert(x.message) }
  }
  const novo = () => {
    const base = { __novo: true }
    for (const c of cols) base[c.k] = c.def !== undefined ? (typeof c.def === 'function' ? c.def() : c.def) : (c.type === 'bool' ? false : '')
    setEdit(base); setErr(null)
  }

  return (
    <section className="bloco">
      <div className="bloco-topo">
        {titulo && <h3>{titulo}</h3>}
        {podeEditar && <button onClick={novo}>+ Novo</button>}
      </div>
      <Erro msg={erro} />
      <div className="rolagem">
        <table>
          <thead><tr>{visiveis.map((c) => <th key={c.k} className={c.type === 'number' || c.type === 'money' ? 'dir' : ''}>{c.label}</th>)}<th /></tr></thead>
          <tbody>
            {dados?.map((r) => (
              <tr key={r[pk]}>
                {visiveis.map((c) => <td key={c.k} className={c.type === 'number' || c.type === 'money' ? 'dir' : ''}>{mostrar(c, r)}</td>)}
                <td className="acoes">
                  {acoes && acoes(r, recarregar)}
                  {podeEditar && <button className="link" onClick={() => { setEdit({ ...r }); setErr(null) }}>Editar</button>}
                  {podeEditar && podeExcluir && <button className="link perigo" onClick={() => excluir(r)}>Excluir</button>}
                </td>
              </tr>
            ))}
            {dados && !dados.length && <tr><td colSpan={visiveis.length + 1} className="vazio">{vazio}</td></tr>}
            {!dados && !erro && <tr><td colSpan={visiveis.length + 1} className="vazio">Carregando…</td></tr>}
          </tbody>
        </table>
      </div>
      {edit && (
        <Modal titulo={(edit.__novo ? 'Novo · ' : 'Editar · ') + (titulo || table)} onClose={() => setEdit(null)}>
          <form onSubmit={salvar} className="form">
            {cols.filter((c) => !c.ro).map((c) => (
              <label key={c.k} className={c.type === 'textarea' ? 'cheio' : ''}>
                <span>{c.label}{c.req && ' *'}</span>
                {c.type === 'select' ? (
                  <select value={edit[c.k] ?? ''} required={c.req} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value, ...(c.aoEscolher ? c.aoEscolher(e.target.value) : {}) })}>
                    <option value="">—</option>
                    {c.options?.map((o) => <option key={o.v} value={o.v}>{o.l}</option>)}
                  </select>
                ) : c.type === 'bool' ? (
                  <input type="checkbox" checked={!!edit[c.k]} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.checked })} />
                ) : c.type === 'textarea' ? (
                  <textarea value={edit[c.k] ?? ''} required={c.req} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value })} />
                ) : (
                  <input type={c.type === 'money' || c.type === 'number' ? 'number' : c.type === 'date' ? 'date' : 'text'} step="any"
                    value={edit[c.k] ?? ''} required={c.req} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value })} />
                )}
                {c.dica && <small>{c.dica}</small>}
              </label>
            ))}
            <Erro msg={err} />
            <div className="form-acoes"><button type="button" className="sec" onClick={() => setEdit(null)}>Cancelar</button><button type="submit">Salvar</button></div>
          </form>
        </Modal>
      )}
    </section>
  )
}
