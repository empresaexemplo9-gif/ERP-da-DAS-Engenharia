import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, num, brl, dataBR, Selo, tentar } from '../lib/util'
import { useApp } from '../App'

export default function Contrato() {
  const { obra, eh, servicos } = useApp()
  const { dados: ind } = useDados(() => q(sb.from('indices').select('grupo')), [])
  const grupos = [...new Set(['pav', 'cap', 'emul', 'dren', 'sinh', 'sinv', 'incc', 'mob', 'adm', ...(ind || []).map((i) => i.grupo)])].sort()
  const edita = eh('diretor', 'engenheiro')
  const [n, setN] = useState(0)
  const { dados, erro, recarregar } = useDados(async () => {
    const [itens, revs] = await Promise.all([
      todos(() => sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo').order('id')),
      q(sb.from('contrato_revisoes').select('*, contrato_qtd(*)').eq('obra_id', obra.id).order('numero')),
    ])
    return { itens, revs }
  }, [obra.id, n])
  const vigente = dados?.revs.filter((r) => r.data_aprovacao).slice(-1)[0]
  const qtd = (rev, item) => rev.contrato_qtd.find((x) => x.item_id === item.id)?.quantidade ?? ''
  const gravar = (rev, item, v) => tentar(
    () => q(sb.from('contrato_qtd').upsert({ revisao_id: rev.id, item_id: item.id, quantidade: Number(v) || 0 })), recarregar)

  return (
    <>
      <Crud table="contrato_itens" titulo="Itens do contrato (planilha de preços)" filter={{ obra_id: obra.id }} order="codigo" podeEditar={edita} aoMudar={() => setN(n + 1)} cols={[
        { k: 'codigo', label: 'Item', req: true }, { k: 'descricao', label: 'Descrição', req: true }, { k: 'unidade', label: 'Un', req: true },
        { k: 'preco_unit', label: 'Preço unitário inicial (PI)', type: 'money', req: true },
        { k: 'grupo_reajuste', label: 'Grupo de reajuste', type: 'select', options: grupos.map((v) => ({ v, l: v })), dica: 'Os grupos são os da tabela de índices de reajuste.' },
        { k: 'dt_licitada', label: 'DT licitada (km)', type: 'number', hide: true, dica: 'Distância de transporte do item na planilha licitada.' }, { k: 'taxa_licitada', label: 'Taxa licitada', type: 'number', hide: true, dica: 'Taxa de aplicação ou de consumo do item na planilha licitada.' },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) },
      ]} />
      <Crud table="contrato_revisoes" titulo="Revisões de projeto (RPFO)" filter={{ obra_id: obra.id }} order="numero" podeEditar={edita} aoMudar={() => setN(n + 1)} cols={[
        { k: 'numero', label: 'Nº', type: 'number', req: true, dica: '0 = projeto original' }, { k: 'nome', label: 'Nome', req: true },
        { k: 'data_aprovacao', label: 'Aprovada pelo cliente em', type: 'date', dica: 'Sem data, a revisão ainda não vale para saldo. Preencha as quantidades antes: depois de aprovada, a revisão não pode mais ser alterada.' },
      ]} />
      <section className="bloco">
        <div className="bloco-topo"><h3>Quantidades por revisão</h3></div>
        <p className="nota">Vale para saldo e medição a última revisão com data de aprovação do cliente. As anteriores ficam preservadas. Revisão aprovada fica congelada: preencha as quantidades antes de informar a data de aprovação e registre mudanças numa nova RPFO. O preço inicial (PI) de item já medido também não muda.</p>
        <Erro msg={erro} />
        <div className="rolagem"><table>
          <thead><tr><th>Item</th><th>Un</th><th className="dir">PI</th>
            {dados?.revs.map((r) => <th key={r.id} className="dir">{r.nome} {r.id === vigente?.id ? <Selo tom="ok">vigente</Selo> : r.data_aprovacao ? <Selo>{dataBR(r.data_aprovacao)}</Selo> : <Selo tom="alerta">em análise</Selo>}</th>)}
            <th className="dir">Valor vigente</th></tr></thead>
          <tbody>
            {dados?.itens.map((i) => (
              <tr key={i.id}><td>{i.codigo} · {i.descricao}</td><td>{i.unidade}</td><td className="dir">{brl(i.preco_unit)}</td>
                {dados.revs.map((r) => <td key={r.id} className="dir">
                  {edita && !r.data_aprovacao ? <input data-edita type="number" step="any" defaultValue={qtd(r, i)} key={r.id + i.id + qtd(r, i)} aria-label={`Quantidade ${i.codigo} ${r.nome}`}
                    onBlur={(e) => String(e.target.value) !== String(qtd(r, i)) && gravar(r, i, e.target.value)} /> : num(qtd(r, i), 4)}
                </td>)}
                <td className="dir">{vigente ? brl((Number(qtd(vigente, i)) || 0) * i.preco_unit) : '—'}</td></tr>
            ))}
            {dados && vigente && dados.itens.length > 0 && <tr className="total"><td colSpan={3 + dados.revs.length}>Valor do contrato a preço inicial, pela revisão vigente ({vigente.nome})</td>
              <td className="dir">{brl(dados.itens.reduce((t, i) => t + (Number(qtd(vigente, i)) || 0) * i.preco_unit, 0))}</td></tr>}
            {dados && (!dados.itens.length || !dados.revs.length) && <tr><td colSpan="9" className="vazio">Cadastre itens e ao menos a revisão 0 (projeto original).</td></tr>}
          </tbody>
        </table></div>
      </section>
      <Reequilibrio obra={obra} />
    </>
  )
}

// simulação de reequilíbrio: o saldo a medir pelo fator de reajuste de uma data futura, contra o fator de hoje
function Reequilibrio({ obra }) {
  const [data, setData] = useState('')
  const { dados, erro } = useDados(() => (data ? q(sb.rpc('reequilibrio_simular', { p_obra: obra.id, p_data: data })) : Promise.resolve(null)), [obra.id, data])
  const t = (k) => (dados || []).reduce((a, x) => a + Number(x[k] || 0), 0)
  return (<section className="bloco"><div className="bloco-topo"><h3>Simulação de reequilíbrio do saldo</h3><label className="linha">Reajustar pelos índices de <input type="date" value={data} onChange={(e) => setData(e.target.value)} aria-label="Data da simulação" /></label></div>
    <p className="nota">Aplica ao saldo a medir de cada item o fator de reajuste da data escolhida (pelos índices e grupos cadastrados) e compara com o fator de hoje, com os arredondamentos e o deságio da medição. É uma simulação: não altera o contrato nem as medições.</p>
    <Erro msg={erro} />
    {dados && <div className="rolagem" style={{ maxHeight: 420 }}><table><thead><tr><th>Item</th><th>Grupo</th><th className="dir">Saldo a medir</th><th className="dir">Preço do contrato</th><th className="dir">Fator hoje</th><th className="dir">Fator na data</th><th className="dir">Saldo hoje</th><th className="dir">Saldo reajustado</th><th className="dir">Diferença</th></tr></thead>
      <tbody>{dados.map((x) => <tr key={x.item_id}><td>{x.codigo} · {x.descricao}</td><td>{x.grupo || '—'}</td><td className="dir">{num(x.saldo)} {x.unidade}</td><td className="dir">{brl(x.preco)}</td><td className="dir">{num(x.fator_atual, 4)}</td><td className="dir">{num(x.fator_novo, 4)}</td><td className="dir">{brl(x.valor_atual)}</td><td className="dir">{brl(x.valor_novo)}</td><td className={'dir ' + (x.diferenca > 0 ? 'pos' : x.diferenca < 0 ? 'neg' : '')}>{brl(x.diferenca)}</td></tr>)}
        {dados.length > 0 && <tr className="total"><td colSpan="6">Total</td><td className="dir">{brl(t('valor_atual'))}</td><td className="dir">{brl(t('valor_novo'))}</td><td className="dir">{brl(t('diferenca'))}</td></tr>}
        {!dados.length && <tr><td colSpan="9" className="vazio">Nenhum item com saldo a medir.</td></tr>}</tbody></table></div>}
  </section>)
}
