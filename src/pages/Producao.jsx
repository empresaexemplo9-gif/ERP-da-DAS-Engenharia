import { sb, q } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, hojeISO, mesBR, Carregando } from '../lib/util'
import { useApp } from '../App'

export default function Producao() {
  const { obra, servicos } = useApp()
  const { dados: frentes } = useDados(() => q(sb.from('equipes').select('nome, servico').eq('obra_id', obra.id).eq('ativo', true).order('nome')), [obra.id])
  const { dados: itens } = useDados(() => q(sb.from('contrato_itens').select('*').eq('obra_id', obra.id).order('codigo')), [obra.id])
  const { dados: mat } = useDados(async () => { const [ins, deps] = await Promise.all([q(sb.from('insumos').select('*').eq('estoque', true).order('descricao')), q(sb.from('depositos').select('*').eq('obra_id', obra.id).eq('ativo', true).order('nome'))]); return { ins, deps } }, [obra.id])
  if (!itens || !mat) return <Carregando />
  const item = (id) => itens.find((i) => i.id === id)
  // 1 estaca = 20 m; a quantidade é calculada pelas dimensões quando não é digitada
  const calcular = (r) => {
    const it = item(r.item_id)
    if (it) { r.servico = it.servico; r.unidade = it.unidade }
    if ((r.quantidade == null) && r.estaca_ini != null && r.estaca_fim != null) {
      const comp = (r.estaca_fim - r.estaca_ini) * 20
      const u = (r.unidade || '').toLowerCase()
      if (u === 'm') r.quantidade = comp
      else if (u === 'm²' || u === 'm2') r.quantidade = comp * (r.largura || 0)
      else if (u === 'm³' || u === 'm3') r.quantidade = comp * (r.largura || 0) * (r.espessura || 0)
    }
    if ((r.insumo_id || r.material_qtd || r.deposito_id) && !(r.insumo_id && r.material_qtd && r.deposito_id)) throw new Error('Para dar baixa no estoque, informe o material, a quantidade aplicada e o depósito de origem.')
    if (r.quantidade == null) throw new Error('Informe a quantidade (ou estacas e dimensões para o cálculo).')
    if (r.mes_previsto_medicao) r.mes_previsto_medicao = r.mes_previsto_medicao.slice(0, 7) + '-01'
    return r
  }
  return (
    <>
      <p className="nota">Lançamento diário do controller a partir da ficha do apontador. Produção executada não equivale a item medido: a medição é feita em “Medição do cliente”.</p>
      <Crud table="producao" titulo="Produção diária" filter={{ obra_id: obra.id }} order="data" asc={false} antesSalvar={calcular} cols={[
        { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO },
        { k: 'item_id', label: 'Item do contrato', type: 'select', options: itens.map((i) => ({ v: i.id, l: `${i.codigo} · ${i.descricao} (${i.unidade})` })),
          aoEscolher: (v) => (item(v) ? { servico: item(v).servico, unidade: item(v).unidade } : {}) },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
        { k: 'frente', label: 'Frente / equipe', lista: (frentes || []).map((f) => f.nome), dica: 'Escolha uma equipe da obra ou digite outra frente.' },
        { k: 'lado', label: 'Lado', type: 'select', hide: true, options: ['LD', 'LE', 'Eixo'].map((v) => ({ v, l: v })) },
        { k: 'estaca_ini', label: 'Estaca inicial', type: 'number', hide: true }, { k: 'estaca_fim', label: 'Estaca final', type: 'number', hide: true },
        { k: 'largura', label: 'Largura (m)', type: 'number', hide: true }, { k: 'espessura', label: 'Espessura (m)', type: 'number', hide: true },
        { k: 'quantidade', label: 'Quantidade', type: 'number', dica: 'Em branco: calcula por estacas (1 estaca = 20 m) × largura × espessura.' },
        { k: 'unidade', label: 'Un', def: 'un' },
        { k: 'mes_previsto_medicao', label: 'Mês previsto de medição', type: 'date', fmt: (v) => (v ? mesBR(v) : '—'), dica: 'Preencha quando for executado e não medido (revisão em análise).' },
        { k: 'insumo_id', label: 'Material aplicado', type: 'select', hide: true, options: mat.ins.map((i) => ({ v: i.id, l: `${i.descricao} (${i.unidade_consumo || i.unidade})` })), dica: 'Dá baixa no estoque físico do depósito.' },
        { k: 'material_qtd', label: 'Quantidade de material', type: 'number', hide: true }, { k: 'deposito_id', label: 'Depósito de origem', type: 'select', hide: true, options: mat.deps.map((d) => ({ v: d.id, l: d.nome })) },
        { k: 'conferido', label: 'Conferido', type: 'bool' }, { k: 'obs', label: 'Observação', type: 'textarea', hide: true },
      ]} />
    </>
  )
}
