import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, MESES, num, tentar, perguntar } from '../lib/util'
import { useApp } from '../App'

const PADRAO = ['pav', 'cap', 'emul', 'dren', 'sinh', 'sinv', 'incc', 'mob', 'adm']

// Tabela mensal de índices de reajuste: uma linha por mês, uma coluna por grupo.
export default function Indices() {
  const { eh } = useApp()
  const edita = eh('diretor', 'financeiro')
  const [ano, setAno] = useState(new Date().getFullYear()); const [extras, setExtras] = useState([])
  const { dados, erro, recarregar } = useDados(() => q(sb.from('indices').select('*').gte('mes', `${ano}-01-01`).lte('mes', `${ano}-12-01`)), [ano])
  const { dados: todos } = useDados(() => q(sb.from('indices').select('grupo')), [ano])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const grupos = [...new Set([...PADRAO, ...(todos || []).map((i) => i.grupo), ...extras])]
  const val = (g, m) => dados.find((i) => i.grupo === g && i.mes === `${ano}-${String(m).padStart(2, '0')}-01`)?.valor ?? ''
  const gravar = (g, m, v) => { const mes = `${ano}-${String(m).padStart(2, '0')}-01`
    tentar(() => (v === '' ? q(sb.from('indices').delete().eq('grupo', g).eq('mes', mes)) : q(sb.from('indices').upsert({ grupo: g, mes, valor: Number(v) }))), recarregar) }
  const novoGrupo = async () => { const r = await perguntar('Novo grupo de reajuste', [{ k: 'g', label: 'Código do grupo (como aparece no item do contrato)', req: true }], { ok: 'Adicionar' }); r && setExtras([...extras, r.g.trim().toLowerCase()]) }
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Índices de reajuste</h3><label className="linha">Ano <input type="number" value={ano} onChange={(e) => setAno(Number(e.target.value))} style={{ width: 96 }} /></label>{edita && <button data-grava className="sec" onClick={novoGrupo}>+ Grupo</button>}</div>
      <p className="nota">Valor do índice de cada grupo em cada mês, atualizado todo mês pelo diretor ou pelo financeiro. O fator de uma medição é o índice do mês dela dividido pelo índice do mês da data-base do contrato (Cadastros → Obras), com 4 casas. Índice já usado em mês fechado só o diretor altera.</p>
      <div className="rolagem"><table>
        <thead><tr><th>Mês</th>{grupos.map((g) => <th key={g} className="dir">{g}</th>)}</tr></thead>
        <tbody>{MESES.map((m, k) => <tr key={m}><td>{m}/{ano}</td>{grupos.map((g) => <td key={g} className="dir">{edita
          ? <input data-edita type="number" step="any" min="0" style={{ minWidth: 86 }} defaultValue={val(g, k + 1)} key={g + ano + k + val(g, k + 1)} aria-label={`Índice ${g} ${m}/${ano}`} onBlur={(e) => String(e.target.value) !== String(val(g, k + 1)) && gravar(g, k + 1, e.target.value)} />
          : (val(g, k + 1) === '' ? '' : num(val(g, k + 1), 4))}</td>)}</tr>)}</tbody>
      </table></div>
    </section>
  )
}
