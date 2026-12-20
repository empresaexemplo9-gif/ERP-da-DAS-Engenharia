import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, dataHora } from '../lib/util'
import { useApp } from '../App'

// o engenheiro vê a trilha das tabelas operacionais da obra; itens sem obra, usuários e pessoal ficam com o diretor
const SO_DIRETOR = ['compra_itens', 'medicao_itens', 'contrato_qtd', 'obras', 'perfis', 'usuario_obras']
const ACAO = { INSERT: 'Criação', UPDATE: 'Alteração', DELETE: 'Exclusão' }
export default function Auditoria() {
  const { obra, eh } = useApp()
  const [tab, setTab] = useState(''); const [soObra, setSoObra] = useState(true)
  const { dados, erro } = useDados(() => {
    let c = sb.from('auditoria').select('*').order('id', { ascending: false }).limit(300)
    if (tab) c = c.eq('tabela', tab)
    if ((soObra || !eh('diretor')) && obra) c = c.eq('obra_id', obra.id)
    return q(c)
  }, [tab, soObra, obra?.id])
  const mudou = (a) => {
    if (a.acao !== 'UPDATE' || !a.antes || !a.depois) return ''
    return Object.keys(a.depois).filter((k) => JSON.stringify(a.antes[k]) !== JSON.stringify(a.depois[k]))
      .map((k) => `${k}: ${JSON.stringify(a.antes[k])} → ${JSON.stringify(a.depois[k])}`).join(' · ')
  }
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Trilha de auditoria</h3>
        <select value={tab} onChange={(e) => setTab(e.target.value)} aria-label="Tabela">
          <option value="">Todas as tabelas</option>
          {['compras', 'compra_itens', 'producao', 'planejamentos', 'medicoes', 'medicao_itens', 'lancamentos_custo', 'fechamentos', 'projecoes', 'contrato_itens', 'contrato_qtd', 'equipamentos', 'equip_apontamentos', 'obras', 'perfis', 'usuario_obras'].filter((t) => eh('diretor') || !SO_DIRETOR.includes(t)).map((t) => <option key={t}>{t}</option>)}
        </select>
        {eh('diretor') && <label className="linha"><input type="checkbox" checked={soObra} onChange={(e) => setSoObra(e.target.checked)} /> Só a obra selecionada</label>}
      </div>
      <Erro msg={erro} />
      <div className="rolagem"><table>
        <thead><tr><th>Quando</th><th>Quem</th><th>Onde</th><th>Ação</th><th>O que mudou (anterior → novo)</th><th>Motivo</th></tr></thead>
        <tbody>
          {dados?.map((a) => <tr key={a.id}><td>{dataHora(a.em)}</td><td>{a.usuario_nome || 'sistema'}</td><td>{a.tabela}</td><td>{ACAO[a.acao]}</td>
            <td style={{ maxWidth: 520, wordBreak: 'break-word' }}>{mudou(a) || <small className="nota">{a.registro_id}</small>}</td><td>{a.motivo || '—'}</td></tr>)}
          {dados && !dados.length && <tr><td colSpan="6" className="vazio">Sem registros.</td></tr>}
        </tbody>
      </table></div>
    </section>
  )
}
