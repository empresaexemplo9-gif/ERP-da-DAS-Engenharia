import { Crud } from '../lib/Crud'
import { hojeISO } from '../lib/util'
import { useApp } from '../App'

export default function OutrosCustos() {
  const { obra, servicos, ccs, eh } = useApp()
  const soCaixa = eh('adm')   // o ADM da obra lança só o caixa da obra
  return (
    <>
      <p className="nota">Custos que não nascem de NF de fornecedor: folha do mês (resumo por serviço e CC), medições de terceiros, caixa da obra e ajustes.
        A medição de equipamentos é gerada na tela “Equipamentos e diesel”. A competência é a data do lançamento. Correções são feitas por cancelamento (exclusão lógica).</p>
      <Crud table="lancamentos_custo" titulo="Lançamentos de custo" filter={{ obra_id: obra.id }} order="data" asc={false} podeExcluir={false} cols={[
        { k: 'data', label: 'Data', type: 'date', req: true, def: hojeISO },
        { k: 'origem', label: 'Origem', type: 'select', req: true, def: soCaixa ? 'caixa' : undefined, options: soCaixa ? [{ v: 'caixa', l: 'Caixa da obra' }] : [{ v: 'folha', l: 'Folha' }, { v: 'terceiro', l: 'Terceiro / subempreiteiro' }, { v: 'caixa', l: 'Caixa da obra' }, { v: 'ajuste', l: 'Ajuste' }],
          fmt: (v) => v },
        { k: 'servico', label: 'Serviço', type: 'select', req: true, options: servicos.map((s) => ({ v: s.codigo, l: s.codigo })) },
        { k: 'cc', label: 'CC', type: 'select', req: true, options: ccs.map((c) => ({ v: c.codigo, l: `${c.codigo} · ${c.nome}` })), fmt: (v) => v },
        { k: 'descricao', label: 'Descrição', req: true }, { k: 'ref', label: 'Documento / referência' },
        { k: 'quantidade', label: 'Quantidade', type: 'number', hide: true }, { k: 'valor_unit', label: 'Valor unitário', type: 'money', hide: true },
        { k: 'valor', label: 'Valor', type: 'money', req: true }, { k: 'cancelado', label: 'Cancelado', type: 'bool' },
        { k: 'criado_por_nome', label: 'Lançado por', ro: true },
      ]} />
    </>
  )
}
