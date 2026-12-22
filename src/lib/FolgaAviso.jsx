import { sb, q } from './sb'
import { useDados, dataBR } from './util'

// Alerta do ciclo de trabalho da obra: dias desde a última folga, perto do limite da regra (padrão 60 dias)
export function FolgaAviso({ obra, n = 0 }) {
  const { dados: f } = useDados(() => q(sb.rpc('obra_folga_situacao', { p_obra: obra.id })).then((r) => (r || [])[0] || null).catch(() => null), [obra.id, n])
  if (!f) return null
  if (f.em_folga) return <p className="aviso">Obra em folga de pagamento até {dataBR(f.folga_fim)}. Os equipamentos não precisam de apontamento dia a dia neste período.</p>
  if (f.dias_corridos < f.ciclo - f.aviso) return null
  return <p className="aviso">{f.dias_corridos >= f.ciclo ? 'A obra passou de' : 'A obra se aproxima de'} {f.ciclo} dias de trabalho sem folga: {f.dias_corridos} dias corridos desde {dataBR(f.desde)} ({f.dias_trabalhados} com produção ou hora de equipamento lançada). Programe a folga de pagamento em Equipamentos e diesel › Apontamento diário.</p>
}
