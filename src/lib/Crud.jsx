import { useState, useEffect } from 'react'
import { sb, q } from './sb'
import { useDados, avisarMudanca, Erro, Modal, Carregando, avisar, brl, num, dataBR, confirmar, perguntar, baixarCSV } from './util'
import { lerPlanilha, numBR, dataISO } from './importar'
import { ligada } from './ferramentas'

const chaveTxt = (x) => String(x ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()

// tabelas em que a exclusão pede motivo, e tabelas em que o diretor grava em mês fechado com justificativa
// tabelas em que a exclusão pede motivo (o banco recusa sem ele); o registro excluído e o motivo ficam na auditoria
const COM_MOTIVO = ['ensaios', 'producao', 'equip_apontamentos', 'contrato_itens', 'alojamentos', 'caixa_reposicoes', 'fin_movimentos', 'comb_cartao', 'terc_contratos', 'alim_taxas', 'fichas', 'chk', 'medicoes', 'planejamentos', 'projecoes',
  'ocorrencias', 'ponto_extras', 'terc_itens', 'anexos_doc', 'colaboradores', 'equipamentos', 'fornecedores', 'depositos', 'contrato_revisoes', 'alim_contratos', 'alim_excecoes', 'obras', 'equipes', 'lancamentos_custo', 'veiculos_terceiros', 'insumos', 'funcoes', 'frente_liberacoes', 'negociacoes_preco']
export const pedirMotivo = async (msg, titulo = 'Excluir registro', ok = 'Excluir') => { const m = await perguntar(titulo, [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }], { msg: (msg ? msg + ' ' : '') + 'O registro excluído e o motivo ficam guardados na auditoria.', ok, perigo: true }); return m ? m.motivo : null }
export const excluirMotivo = (tabela, id, motivo) => q(sb.rpc('excluir_com_motivo', { p_tabela: tabela, p_id: id, p_motivo: motivo }))
const MES_FECHADO = ['producao', 'equip_apontamentos', 'lancamentos_custo']
const ehDiretor = async () => { try { return (await q(sb.rpc('meu_perfil'))) === 'diretor' } catch { return false } }
const justificativa = async () => { const r = await perguntar('Mês fechado: gravar como diretor', [{ k: 'j', label: 'Justificativa', type: 'textarea', req: true }], { msg: 'Este mês já está fechado. Como diretor, você pode gravar sem reabrir o mês; a justificativa fica na auditoria junto com a alteração.', ok: 'Gravar com justificativa', perigo: true }); return r ? r.j : null }

// Tabela + formulário genéricos. cols: {k, label, type, options, req, hide, fmt, ro, def}
export function Crud({ table, cols, filter = {}, defaults = {}, order = 'id', asc = true, podeEditar = true, podeExcluir = true, podeCriar = true,
  titulo, pk = 'id', aoMudar, acoes, travada, vazio = 'Nenhum registro.', antesSalvar, limite = 500, consulta, chave = '', importavel = false, novoCom = null, aposInserir }) {
  const [busca, setBusca] = useState('')
  // lista maior que o limite: a busca passa a ser feita no servidor, nos campos de texto, para alcançar o que não foi carregado
  const [termoSrv, setTermoSrv] = useState(''); const [truncado, setTruncado] = useState(false); const [srv, setSrv] = useState(false)
  const colsTexto = cols.filter((c) => (!c.type || c.type === 'textarea') && !c.fmt).map((c) => c.k)
  const { dados, erro, recarregar } = useDados(
    async () => { const base = () => { let c = sb.from(table).select('*').match(filter); if (consulta) c = consulta(c); return c }
      const fim = (c) => q(c.order(order, { ascending: asc }).limit(limite))
      if (termoSrv && colsTexto.length) { try { const d = await fim(base().or(colsTexto.map((k) => `${k}.ilike.*${termoSrv}*`).join(','))); setSrv(true); return d } catch { /* coluna que não é texto: segue com a lista comum */ } }
      const d = await fim(base()); setSrv(false); setTruncado(d.length >= limite); return d },
    [table, JSON.stringify(filter), chave, termoSrv])
  useEffect(() => { if (!truncado && !termoSrv) return
    const t = setTimeout(() => setTermoSrv(busca.trim().replace(/[^\p{L}\p{N} .\-_/@]/gu, ' ').replace(/\s+/g, ' ').trim()), 400); return () => clearTimeout(t) }, [busca, truncado])
  const [edit, setEdit] = useState(null)
  const [err, setErr] = useState(null)
  const [ocupado, setOcupado] = useState(false)
  const visiveis = cols.filter((c) => !c.hide)
  // carga por planilha (CSV do Excel): a primeira linha traz os nomes das colunas, iguais aos do modelo
  const colsImp = cols.filter((c) => !c.ro && c.type !== 'file')
  const modelo = () => baixarCSV(`modelo_${table}.csv`, colsImp.map((c) => c.label), [])
  const importarArq = async (arq) => {
    if (!arq) return
    setErr(null); setOcupado(true)
    try {
      const linhas = await lerPlanilha(arq); if (linhas.length < 2) throw new Error('A planilha precisa da linha de títulos e de ao menos uma linha de dados.')
      const cab = linhas[0].map(chaveTxt); const mapa = colsImp.map((c) => [c, cab.findIndex((h) => h === chaveTxt(c.label) || h === chaveTxt(c.k))])
      const falt = mapa.filter(([c, i]) => c.req && i < 0 && c.def === undefined && filter[c.k] === undefined && defaults[c.k] === undefined).map(([c]) => c.label)
      if (falt.length) throw new Error('Faltam na planilha as colunas obrigatórias: ' + falt.join(', ') + '. Baixe o modelo para ver os títulos.')
      const regs = linhas.slice(1).map((l, n) => { const r = { ...defaults, ...filter }
        for (const [c, i] of mapa) { let v = i < 0 ? '' : l[i] ?? ''
          if (v === '') { if (c.def !== undefined && r[c.k] === undefined) r[c.k] = typeof c.def === 'function' ? c.def() : c.def; continue }
          if (c.type === 'money' || c.type === 'number') { v = numBR(v); if (v == null || isNaN(v)) throw new Error(`Linha ${n + 2}: "${c.label}" não é um número.`) }
          else if (c.type === 'date') { v = dataISO(v); if (!v) throw new Error(`Linha ${n + 2}: "${c.label}" não é uma data.`) }
          else if (c.type === 'bool') v = ['sim', 's', '1', 'true', 'x'].includes(chaveTxt(v))
          else if (c.type === 'select') { const o = c.options?.find((x) => chaveTxt(x.v) === chaveTxt(v) || chaveTxt(x.l) === chaveTxt(v)); if (!o) throw new Error(`Linha ${n + 2}: "${v}" não é uma opção de "${c.label}".`); v = o.v }
          r[c.k] = v }
        const falta = colsImp.find((c) => c.req && (r[c.k] === undefined || r[c.k] === '')); if (falta) throw new Error(`Linha ${n + 2}: falta "${falta.label}".`)
        return antesSalvar ? antesSalvar(r) : r })
      if (!(await confirmar(`${regs.length} registro(s) serão incluídos em “${titulo || table}”. Se algum já existir ou estiver errado, nada é gravado.`, { titulo: 'Importar planilha', ok: 'Importar' }))) return
      await q(sb.from(table).insert(regs)); avisar(`${regs.length} registro(s) importado(s).`, 'ok'); recarregar(); aoMudar && aoMudar(); avisarMudanca()
    } catch (x) { avisar(x.message) } finally { setOcupado(false) }
  }

  const mostrar = (c, r) => {
    const v = r[c.k]
    if (c.fmt) return c.fmt(v, r)
    if (c.type === 'file') return v ? <button className="link" onClick={async () => { const { data, error } = await sb.storage.from(c.bucket).createSignedUrl(v, 300); if (error) avisar(error.message); else window.open(data.signedUrl, '_blank', 'noopener') }}>Abrir</button> : '—'
    if (c.type === 'select') return c.options?.find((o) => String(o.v) === String(v))?.l ?? v ?? '—'
    if (c.type === 'money') return brl(v)
    if (c.type === 'number') return num(v, 4)
    if (c.type === 'date') return dataBR(v)
    if (c.type === 'bool') return v ? 'Sim' : 'Não'
    return v ?? '—'
  }

  const salvar = async (e) => {
    e.preventDefault(); if (ocupado) return
    setErr(null); setOcupado(true)
    try {
      let reg = {}
      for (const c of cols) {
        if (c.ro || c.soTela) continue   // soTela: campo de apoio do formulário (ex.: puxar do cadastro), não é coluna da tabela
        let v = edit[c.k]
        if (v === '' || v === undefined) v = null
        if (v != null && (c.type === 'number' || c.type === 'money')) v = Number(v)
        if (v != null && c.type === 'datetime') v = new Date(v).toISOString()
        reg[c.k] = v
      }
      if (antesSalvar) reg = antesSalvar(reg)
      try {
        if (edit.__novo && aposInserir) await aposInserir(await q(sb.from(table).insert({ ...defaults, ...filter, ...reg }).select().single()), edit)
        else if (edit.__novo) await q(sb.from(table).insert({ ...defaults, ...filter, ...reg }))
        else await q(sb.from(table).update(reg).eq(pk, edit.__pk ?? edit[pk]))
      } catch (x) {   // mês fechado: o diretor pode gravar com justificativa, sem reabrir o mês
        if (!(/Mês fechado/i.test(x.message) && MES_FECHADO.includes(table) && await ehDiretor())) throw x
        const j = await justificativa(); if (!j) throw x
        await q(sb.rpc('diretor_mes_fechado', { p_tabela: table, p_op: edit.__novo ? 'incluir' : 'alterar', p_id: edit.__novo ? null : (edit.__pk ?? edit[pk]), p_dados: edit.__novo ? { ...defaults, ...filter, ...reg } : reg, p_motivo: j }))
      }
      setEdit(null); recarregar(); aoMudar && aoMudar(); avisarMudanca()
    } catch (x) { setErr(/Failed to fetch|NetworkError|Load failed/i.test(x.message) ? 'Sem conexão com o servidor. Nada foi gravado; tente de novo.' : x.message) }
    finally { setOcupado(false) }
  }
  const excluir = async (r) => {
    // produção e apontamento de equipamento só saem com motivo, que fica na auditoria junto com o registro
    if (COM_MOTIVO.includes(table)) { const m = await perguntar('Excluir registro', [{ k: 'motivo', label: 'Motivo da exclusão', type: 'textarea', req: true }], { msg: 'O registro excluído e o motivo ficam guardados na auditoria.', ok: 'Excluir', perigo: true }); if (!m) return
      try { await q(sb.rpc('excluir_com_motivo', { p_tabela: table, p_id: r[pk], p_motivo: m.motivo })); recarregar(); aoMudar && aoMudar(); avisarMudanca() }
      catch (x) { if (/Mês fechado/i.test(x.message) && MES_FECHADO.includes(table) && await ehDiretor()) { const j = await justificativa(); if (!j) return
          try { await q(sb.rpc('diretor_mes_fechado', { p_tabela: table, p_op: 'excluir', p_id: r[pk], p_dados: {}, p_motivo: j })); recarregar(); aoMudar && aoMudar(); avisarMudanca() } catch (y) { avisar(y.message) } return }
        if (!/excluir_com_motivo|schema cache/i.test(x.message)) return avisar(x.message)
        try { await q(sb.from(table).delete().eq(pk, r[pk])); recarregar(); aoMudar && aoMudar(); avisarMudanca() } catch (y) { avisar(y.message) } }   // banco ainda sem a função: exclui como antes
      return }
    if (!(await confirmar('Este registro será excluído. Deseja continuar?', { titulo: 'Excluir registro', ok: 'Excluir', perigo: true }))) return
    try { await q(sb.from(table).delete().eq(pk, r[pk])); recarregar(); aoMudar && aoMudar(); avisarMudanca() } catch (x) { avisar(x.message) }
  }
  const pkEditavel = pk !== 'id' && cols.some((c) => c.k === pk && !c.ro)
  const abrirEdicao = (r) => { setEdit({ ...r, ...Object.fromEntries(cols.filter((c) => c.virtual).map((c) => [c.k, c.virtual(r)])), __pk: r[pk] }); setErr(null)
    if (pkEditavel) sb.rpc('cadastro_em_uso', { p_tabela: table, p_chave: String(r[pk]) }).then(({ data, error }) => setEdit((x) => (x && x.__pk === r[pk] ? { ...x, __pkTravado: error ? true : !!data } : x))) }
  const novo = () => {
    const base = { __novo: true }
    for (const c of cols) base[c.k] = c.def !== undefined ? (typeof c.def === 'function' ? c.def() : c.def) : (c.type === 'bool' ? false : '')
    setEdit(base); setErr(null)
  }
  // abre o formulário de novo registro já preenchido (ex.: dados lidos de uma foto), para a pessoa conferir e salvar
  useEffect(() => { if (!novoCom) return
    const base = { __novo: true }
    for (const c of cols) base[c.k] = c.def !== undefined ? (typeof c.def === 'function' ? c.def() : c.def) : (c.type === 'bool' ? false : '')
    setEdit({ ...base, ...novoCom.valores }); setErr(null) /* eslint-disable-next-line */ }, [novoCom])

  const termo = busca.trim().toLowerCase()
  const linhas = dados && termo && !srv ? dados.filter((r) => visiveis.some((c) => String(mostrar(c, r) ?? '').toLowerCase().includes(termo))) : dados

  return (
    <section className="bloco">
      <div className="bloco-topo">
        {titulo ? <h3>{titulo}</h3> : <span style={{ flex: 1 }} />}
        {dados && (dados.length > 8 || srv || busca) && <input type="search" className="busca" placeholder="Buscar…" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label={'Buscar em ' + (titulo || table)} />}
        {importavel && podeEditar && podeCriar && ligada('recurso:importar_planilha') && <><button data-grava className="link" onClick={modelo}>Baixar modelo</button><label data-grava className="botao sec" title="Aceita a planilha do Excel (.xlsx) ou CSV, com os títulos das colunas na primeira linha">Importar planilha<input type="file" accept=".xlsx,.csv,.txt" hidden disabled={ocupado} onChange={(e) => { importarArq(e.target.files[0]); e.target.value = '' }} aria-label={'Importar planilha em ' + (titulo || table)} /></label></>}
        {podeEditar && podeCriar && <button data-grava onClick={novo}>+ Novo</button>}
      </div>
      <Erro msg={erro} />
      <div className="rolagem">
        <table>
          <thead><tr>{visiveis.map((c) => <th key={c.k} className={c.type === 'number' || c.type === 'money' ? 'dir' : ''}>{c.label}</th>)}<th /></tr></thead>
          <tbody>
            {linhas?.map((r) => (
              <tr key={r[pk]}>
                {visiveis.map((c) => <td key={c.k} className={c.type === 'number' || c.type === 'money' ? 'dir' : ''}>{mostrar(c, r)}</td>)}
                <td className="acoes">
                  {acoes && acoes(r, recarregar)}
                  {podeEditar && travada && travada(r) ? <small className="nota" title={travada(r)}>protegido</small> : <>
                    {podeEditar && <button data-grava className="link" onClick={() => abrirEdicao(r)}>Editar</button>}
                    {podeEditar && podeExcluir && <button data-grava className="link perigo" onClick={() => excluir(r)}>Excluir</button>}</>}
                </td>
              </tr>
            ))}
            {linhas && !linhas.length && <tr><td colSpan={visiveis.length + 1} className="vazio">{termo ? 'Nada encontrado para a busca.' : vazio}</td></tr>}
            {!dados && !erro && <tr><td colSpan={visiveis.length + 1} className="vazio"><Carregando /></td></tr>}
          </tbody>
        </table>
      </div>
      {dados && (dados.length > 8 || srv) && <p className="rodape-tabela">{srv ? `${dados.length} registro(s) encontrado(s) na busca pelos campos de texto` : `${termo ? `${linhas.length} de ${dados.length}` : dados.length} registro(s)`}{dados.length >= limite ? ` · a lista mostra só os ${limite} primeiros na ordem da tela; ${srv ? 'refine a busca' : 'use a busca para achar os demais'}` : ''}</p>}
      {edit && (
        <Modal titulo={(edit.__novo ? 'Novo · ' : 'Editar · ') + (titulo || table)} onClose={() => setEdit(null)}>
          <form onSubmit={salvar} className="form">
            {cols.filter((c) => !c.ro).map((c) => (
              <label key={c.k} className={c.type === 'textarea' ? 'cheio' : ''}>
                <span>{c.label}{c.req && ' *'}</span>
                {c.type === 'file' ? (<>
                  <input type="file" accept=".pdf,image/*" required={c.req && !edit[c.k]} aria-label={c.label} onChange={async (e) => { const arq = e.target.files[0]; if (!arq) return
                    const caminho = `${c.pasta}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`; setOcupado(true)
                    const { error } = await sb.storage.from(c.bucket).upload(caminho, arq); setOcupado(false)
                    if (error) setErr(error.message); else setEdit((x) => ({ ...x, [c.k]: caminho })) }} />
                  {edit[c.k] && <small>Arquivo anexado.</small>}</>
                ) : c.type === 'select' ? (
                  <select value={edit[c.k] ?? ''} required={c.req} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value, ...(c.aoEscolher ? c.aoEscolher(e.target.value, edit) : {}) })}>
                    <option value="">—</option>
                    {(c.optionsDe ? c.optionsDe(edit) : c.options)?.map((o) => <option key={o.v} value={o.v}>{o.l}</option>)}
                  </select>
                ) : c.type === 'bool' ? (
                  <input type="checkbox" checked={!!edit[c.k]} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.checked })} />
                ) : c.type === 'textarea' ? (
                  <textarea value={edit[c.k] ?? ''} required={c.req} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value })} />
                ) : c.type === 'datetime' ? (
                  <input type="datetime-local" required={c.req} value={edit[c.k] ? (() => { const d = new Date(edit[c.k]); return isNaN(d) ? '' : new Date(d - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16) })() : ''} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value })} />
                ) : (
                  <input type={c.type === 'money' || c.type === 'number' ? 'number' : c.type === 'date' ? 'date' : c.type === 'time' ? 'time' : 'text'} step="any"
                    value={edit[c.k] ?? ''} required={c.req} list={c.lista ? 'lista-' + c.k : undefined} onChange={(e) => setEdit({ ...edit, [c.k]: e.target.value })}
                    disabled={!edit.__novo && c.k === pk && pkEditavel && edit.__pkTravado !== false} />
                )}
                {!edit.__novo && c.k === pk && pkEditavel && edit.__pkTravado && <small>Já está em uso em lançamentos e não pode mais mudar. Os demais campos continuam editáveis; para deixar de usar, marque como inativo ou cadastre outro.</small>}
                {c.lista && <datalist id={'lista-' + c.k}>{c.lista.map((v) => <option key={v} value={v} />)}</datalist>}
                {c.dica && <small>{c.dica}</small>}
                {c.dicaDe && c.dicaDe(edit, setEdit)}
              </label>
            ))}
            <Erro msg={err} />
            <div className="form-acoes"><button type="button" className="sec" onClick={() => setEdit(null)}>Cancelar</button><button data-grava type="submit" disabled={ocupado}>{ocupado ? 'Salvando…' : 'Salvar'}</button></div>
          </form>
        </Modal>
      )}
    </section>
  )
}
