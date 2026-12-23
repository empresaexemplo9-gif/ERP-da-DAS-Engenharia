import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, Selo, PERFIS, dataHora, tentar } from '../lib/util'
import { useApp } from '../App'
import { TIPOS as TIPOS_DIA } from './Ponto'

// Regras da empresa: definições que podem mudar sem programação. Cada regra tem um padrão (o comportamento de sempre),
// um valor geral e, quando faz sentido, um valor próprio da obra, que vale sobre o geral.
const PF = ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip', 'financeiro', 'dp']
const REFS = [['cafe', 'Café'], ['almoco', 'Almoço'], ['lanche', 'Lanche'], ['jantar', 'Jantar']]
export const REGRAS = [
  { g: 'Acesso e alçadas', k: 'mfa_perfis', t: 'perfis', padrao: [], so: 'geral', titulo: 'Verificação em duas etapas obrigatória para os perfis', desc: 'Quem está num perfil marcado só acessa os dados depois de entrar com o código do aplicativo autenticador. Para exigir do diretor, grave a regra já usando a segunda etapa.' },
  { g: 'Acesso e alçadas', k: 'diretor_aprova_nivel_engenheiro', t: 'bool', padrao: true, titulo: 'Diretor pode aprovar o nível do engenheiro', desc: 'Compras, medições de locação e de terceiros, DGP e custos de terceiros. Desligada: o nível do engenheiro é só do engenheiro; o diretor aprova o nível seguinte.' },
  { g: 'Acesso e alçadas', k: 'bloquear_usuario_no_desligamento', t: 'bool', padrao: false, so: 'geral', titulo: 'Tirar o acesso do usuário quando o funcionário é desligado', desc: 'Vale para usuários ligados a um funcionário em “Usuários e acessos”. O diretor não é bloqueado.' },
  { g: 'Acesso e alçadas', k: 'controller_ve_pessoal', t: 'bool', padrao: false, titulo: 'Controller vê cadastro de pessoal e ponto', desc: 'Só consulta, sem salário e sem folha.' },
  { g: 'Acesso e alçadas', k: 'admissao_na_perfis', t: 'perfis', padrao: ['adm', 'dp', 'diretor'], so: 'geral', titulo: 'Quem marca “não se aplica” no checklist admissional', desc: 'Documentos que o sistema já reserva ao DP continuam só do DP.' },
  { g: 'Planejamento e produção', k: 'plano_imposto_modo', t: 'opcao', padrao: 'plano', ops: [['plano', 'Percentual digitado no planejamento'], ['modulo', 'Sempre o percentual do módulo de impostos']], titulo: 'Imposto do planejado' },
  { g: 'Planejamento e produção', k: 'negociacao_exige_aprovacao', t: 'bool', padrao: false, titulo: 'Negociação de preço precisa da aprovação do diretor', desc: 'Para aplicar o preço negociado ao planejamento ou à projeção. Desligada: o engenheiro registra e aplica.' },
  { g: 'Planejamento e produção', k: 'avanco_estacas_grupo', t: 'numero', padrao: 25, titulo: 'Tamanho do grupo no avanço físico por estacas', desc: 'Quantas estacas formam cada linha do avanço físico em Relatórios e painéis. Padrão: 25 estacas.' },
  { g: 'Planejamento e produção', k: 'avanco_material_tolerancia', t: 'numero', padrao: 5, titulo: 'Tolerância de material no avanço por estacas (%)', desc: 'Diferença entre material previsto e realizado, em cada grupo de estacas, a partir da qual o relatório destaca excesso ou falta. Padrão: 5%.' },
  { g: 'Planejamento e produção', k: 'topografia_modo', t: 'opcao', padrao: 'nenhum', ops: [['nenhum', 'Sem controle'], ['aviso', 'Avisa ao gravar a produção'], ['bloqueia', 'Bloqueia a produção sem liberação']], titulo: 'Liberação de frente pela topografia', desc: 'As liberações são registradas pelo engenheiro na tela de produção, por serviço e frente.' },
  { g: 'Compras e fechamento', k: 'medicao_desconto_custo', t: 'opcao', padrao: 'nao', ops: [['nao', 'Só abate o valor a pagar'], ['abate', 'Abate também o custo do serviço']], titulo: 'Desconto na medição do terceiro', desc: 'Diesel, peças ou serviços fornecidos pela obra e descontados do terceiro. Padrão: o custo do serviço fica pelo valor apurado e o desconto reduz só o pagamento. Créditos sempre somam no custo; adiantamento nunca é custo.' },
  { g: 'Planejamento e produção', k: 'resumo_desvio_pct', t: 'numero', padrao: 85, titulo: 'Eficiência mínima sem justificativa no resumo diário (%)', desc: 'Com algum serviço abaixo deste percentual do planejado, o resumo do dia só é validado com a observação do controller. Em branco: nunca exige. Padrão: 85.' },
  { g: 'Compras e fechamento', k: 'req_aprova', t: 'opcao', padrao: 'engenheiro', ops: [['engenheiro', 'Engenheiro ou diretor'], ['diretor', 'Só o diretor']], titulo: 'Quem aprova a requisição de compra', desc: 'A requisição aprovada vira autorização de compra com o valor exato para o fornecedor local.' },
  { g: 'Compras e fechamento', k: 'req_limite_engenheiro', t: 'numero', padrao: null, titulo: 'Valor máximo da requisição que o engenheiro aprova (R$)', desc: 'Acima deste valor, só o diretor aprova. Em branco: o engenheiro aprova qualquer valor.' },
  { g: 'Compras e fechamento', k: 'req_manutencao_efeito', t: 'opcao', padrao: 'nada', ops: [['nada', 'Por conta da obra (não desconta)'], ['desconta', 'Desconta do terceiro dono do equipamento']], titulo: 'Manutenção preventiva em equipamento de terceiro', desc: 'Padrão: como na planilha de requisições, só adiantamento abate e só crédito soma na medição; fornecimento e manutenção preventiva não alteram.' },
  { g: 'Compras e fechamento', k: 'medicao_preenche_sozinha', t: 'bool', padrao: true, titulo: 'Medição do terceiro já nasce preenchida', desc: 'Ao criar a medição, as quantidades vêm reunidas dos apontamentos do equipamento, das fichas de viagens, dos tickets e da produção do período. Desligado: a medição nasce em branco e o botão “Sugerir” reúne quando pedido.' },
  { g: 'Compras e fechamento', k: 'medicao_diesel_desconta', t: 'bool', padrao: false, titulo: 'Descontar sozinho o diesel fornecido ao equipamento do terceiro', desc: 'Ligado: os abastecimentos apontados no equipamento do contrato entram como desconto ao criar ou atualizar a medição, pelo preço médio das compras. Padrão: o abastecimento aparece na medição e o desconto é incluído com um clique, caso a caso.' },
  { g: 'Compras e fechamento', k: 'medicao_exige_assinatura', t: 'bool', padrao: false, titulo: 'Exigir assinatura digital do terceiro', desc: 'Ligado: a medição só segue para aprovação depois que o terceiro assina pelo link. Padrão: vale a assinatura pelo link ou o documento do terceiro anexado (medição assinada em papel, NF ou recibo).' },
  { g: 'Compras e fechamento', k: 'medicao_bloqueia_sobreposicao', t: 'bool', padrao: false, titulo: 'Bloquear medições com período sobreposto', desc: 'Ligado: o sistema recusa duas medições do mesmo contrato com dias em comum. Padrão: permite (para medição complementar) e avisa na tela e no documento.' },
  { g: 'Compras e fechamento', k: 'boleto_divergente_bloqueia', t: 'bool', padrao: false, titulo: 'Bloquear o pagamento de boleto que não fecha com as ordens de compra', desc: 'Desligada: o financeiro vê o alerta e decide. Ligada: o título de boleto divergente não é programado nem pago até o boleto ser corrigido ou o diretor aceitar a diferença com justificativa.' },
  { g: 'Compras e fechamento', k: 'boleto_tolerancia', t: 'numero', padrao: 0, so: 'geral', titulo: 'Tolerância na conferência do boleto (R$)', desc: 'Diferença máxima entre o valor do boleto e a soma das ordens de compra vinculadas que ainda conta como “confere”. Zero = precisa fechar no centavo.' },
  { g: 'Compras e fechamento', k: 'req_validade_dias', t: 'numero', padrao: 7, titulo: 'Validade da autorização de compra (dias)', desc: 'Prazo que sai impresso na autorização quando o solicitante não informa outro. Padrão: 7 dias.' },
  { g: 'Equipamentos', k: 'abast_foto_obrigatoria', t: 'bool', padrao: false, titulo: 'Exigir foto no lançamento do abastecimento', desc: 'Ligada, a tela de abastecimentos só grava um abastecimento novo com ao menos uma foto (bomba, medidor ou cupom). Padrão: a foto é opcional.' },
  { g: 'Equipamentos', k: 'folga_ciclo_dias', t: 'numero', padrao: 60, titulo: 'Dias de trabalho até a folga de pagamento', desc: 'Dias corridos desde a última folga em que a obra deve parar para a folga. Padrão: 60.' },
  { g: 'Equipamentos', k: 'folga_aviso_dias', t: 'numero', padrao: 10, titulo: 'Antecedência do alerta de folga (dias)', desc: 'O alerta aparece no painel e em Equipamentos quando faltar este número de dias para o limite. Padrão: 10.' },
  { g: 'Planejamento e produção', k: 'he_prod_limite', t: 'numero', padrao: null, titulo: 'Alerta de hora extra por unidade produzida (h por unidade)', desc: 'No quadro de horas extras × produção por equipe, destaca a equipe que passar deste número. Em branco: sem alerta.' },
  { g: 'Compras e fechamento', k: 'custo_compra_desde_lancamento', t: 'bool', padrao: false, titulo: 'Compra vira custo (pendente) já no lançamento', desc: 'Desligada: só depois de enviada para aprovação.' },
  { g: 'Compras e fechamento', k: 'nf_pos_fechamento', t: 'opcao', padrao: 'mes_aberto', ops: [['mes_aberto', 'Entra no mês de custo em aberto'], ['reabrir', 'Só segue depois de o diretor reabrir o mês da nota']], titulo: 'Nota que chega com o mês já fechado' },
  { g: 'Compras e fechamento', k: 'rd_projetado', t: 'opcao', padrao: 'plano', ops: [['plano', 'Planejamento aprovado'], ['projecao', 'Última projeção salva do ano']], titulo: '“Projetado” no RD do mês', desc: 'Com a projeção, Projetado I e II passam a ser o custo do mês na última projeção salva.' },
  { g: 'Pessoal e alimentação', k: 'ponto_tipos_restritos', t: 'tipos', padrao: {}, titulo: 'Tipos de dia do ponto restritos a perfis', desc: 'Sem marcação, qualquer perfil que lança ponto pode usar o tipo.' },
  { g: 'Pessoal e alimentação', k: 'alim_elegibilidade', t: 'refeicoes', padrao: null, titulo: 'Refeições a que cada grupo tem direito', desc: 'Sem a regra, todos têm direito a todas. O ponto recusa refeição fora da regra.' },
  { g: 'Planejamento e produção', k: 'medicao_acima_saldo', t: 'opcao', padrao: 'avisa', ops: [['avisa', 'Avisa e pede confirmação'], ['bloqueia', 'Bloqueia a aprovação']], titulo: 'Medição do cliente acima do saldo da revisão vigente', desc: 'Quando o medido acumulado mais a quantidade da medição passa da quantidade da RPFO vigente do item.' },
  { g: 'Pessoal e alimentação', k: 'ponto_antecipado', t: 'bool', padrao: false, titulo: 'Permitir enviar o ponto antes do fim do período e lançar ponto em data futura', desc: 'Sem a regra, o ponto só é enviado depois do último dia do período e só férias (FE) podem ser lançadas adiante.' },
  { g: 'Pessoal e alimentação', k: 'alim_max_refeicoes_dia', t: 'numero', padrao: null, titulo: 'Teto de refeições por colaborador por dia', desc: 'Em branco: sem teto.' },
  { g: 'Impostos e contabilidade', k: 'iss_modo', t: 'opcao', padrao: 'municipio', ops: [['municipio', 'Alíquota dos municípios da obra'], ['fixo', 'Percentual fixo'], ['media3', 'Média do ISS retido nos 3 meses anteriores']], titulo: 'ISS sobre o faturamento' },
  { g: 'Impostos e contabilidade', k: 'iss_pct_fixo', t: 'numero', padrao: 4, titulo: 'ISS fixo (%)', desc: 'Usado no modo fixo e quando a média de 3 meses não tem base.' },
  { g: 'Impostos e contabilidade', k: 'imposto_pct_obra', t: 'numero', padrao: null, so: 'obra', titulo: 'Alíquota total de impostos própria desta obra (%)', desc: 'Para cliente com tributação diferente. Em branco: vale o módulo de impostos.' },
  { g: 'Impostos e contabilidade', k: 'ctb_export', t: 'layout', padrao: { sep: ';', decimal: ',', data: 'dd/mm/aaaa', cabecalho: true }, so: 'geral', titulo: 'Layout do arquivo para o contador', desc: 'Separador, decimal, formato da data e linha de cabeçalho do arquivo de lançamentos.' },
]
const igual = (a, b) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null)

export default function Regras() {
  const { obra, eh, recarregarApp } = useApp(); const edita = eh('diretor')
  const { dados, erro, recarregar } = useDados(() => q(sb.from('regras').select('*')), [])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const linha = (k, o) => dados.find((r) => r.chave === k && (o ? r.obra_id === o : r.obra_id == null))
  const gravar = (R, o, v) => tentar(async () => { const atual = linha(R.k, o)
    if (v === undefined || (o == null && igual(v, R.padrao))) { if (atual) await q(sb.from('regras').delete().eq('id', atual.id)) }
    else if (atual) await q(sb.from('regras').update({ valor: v }).eq('id', atual.id))
    else await q(sb.from('regras').insert({ chave: R.k, obra_id: o, valor: v })) }, () => { recarregar(); recarregarApp && recarregarApp() }, 'Regra gravada.')
  // editor de um valor (geral ou da obra); v === undefined significa “seguir o padrão / a regra geral”
  const Editor = ({ R, o }) => { const reg = linha(R.k, o); const herdado = o ? (linha(R.k, null)?.valor ?? R.padrao) : R.padrao; const v = reg ? reg.valor : undefined; const ef = v === undefined ? herdado : v; const dis = !edita
    const rot = o ? 'seguir a regra geral' : 'padrão'
    if (R.t === 'bool') return <select disabled={dis} value={v === undefined ? '' : String(v)} onChange={(e) => gravar(R, o, e.target.value === '' ? undefined : e.target.value === 'true')} aria-label={R.titulo}><option value="">{rot} ({herdado ? 'sim' : 'não'})</option><option value="true">Sim</option><option value="false">Não</option></select>
    if (R.t === 'opcao') return <select disabled={dis} value={v === undefined ? '' : v} onChange={(e) => gravar(R, o, e.target.value === '' ? undefined : e.target.value)} aria-label={R.titulo}><option value="">{rot} ({R.ops.find((x) => x[0] === herdado)?.[1]})</option>{R.ops.map(([a, b]) => <option key={a} value={a}>{b}</option>)}</select>
    if (R.t === 'numero') return <input type="number" step="any" disabled={dis} style={{ width: 130 }} defaultValue={v ?? ''} key={R.k + (o || '') + (v ?? '')} placeholder={herdado == null ? 'sem valor' : rot + ': ' + herdado} aria-label={R.titulo}
      onBlur={(e) => { const n = e.target.value === '' ? undefined : Number(e.target.value); !igual(n, v) && gravar(R, o, n) }} />
    if (R.t === 'perfis') return <span className="linha" style={{ flexWrap: 'wrap', gap: 10 }}>{PF.map((p) => <label key={p} className="linha" style={{ gap: 4 }}><input type="checkbox" disabled={dis} checked={(ef || []).includes(p)} onChange={(e) => gravar(R, o, e.target.checked ? [...(ef || []), p] : (ef || []).filter((x) => x !== p))} />{PERFIS[p] || p}</label>)}</span>
    if (R.t === 'tipos') return <table><thead><tr><th>Tipo de dia</th>{['adm', 'dp', 'engenheiro', 'diretor'].map((p) => <th key={p}>{PERFIS[p]}</th>)}</tr></thead>
      <tbody>{Object.entries(TIPOS_DIA).map(([t, nome]) => <tr key={t}><td>{t} · {nome}</td>{['adm', 'dp', 'engenheiro', 'diretor'].map((p) => <td key={p}><input type="checkbox" disabled={dis} checked={(ef?.[t] || []).includes(p)} aria-label={`${t} restrito a ${p}`}
        onChange={(e) => { const l = e.target.checked ? [...(ef?.[t] || []), p] : (ef?.[t] || []).filter((x) => x !== p); const n = { ...(ef || {}) }; if (l.length) n[t] = l; else delete n[t]; gravar(R, o, Object.keys(n).length || o ? n : undefined) }} /></td>)}</tr>)}</tbody></table>
    if (R.t === 'refeicoes') return <table><thead><tr><th>Grupo</th>{REFS.map(([, l]) => <th key={l}>{l}</th>)}<th /></tr></thead>
      <tbody>{[['direto', 'Campo (diretos)'], ['indireto', 'Escritório (indiretos)']].map(([t, nome]) => { const tem = ef && ef[t] != null; const l = tem ? ef[t] : REFS.map((x) => x[0])
        return <tr key={t}><td>{nome}</td>{REFS.map(([r]) => <td key={r}><input type="checkbox" disabled={dis} checked={l.includes(r)} aria-label={`${nome} ${r}`} onChange={(e) => gravar(R, o, { ...(ef || {}), [t]: e.target.checked ? [...l, r] : l.filter((x) => x !== r) })} /></td>)}
          <td>{tem ? <Selo tom="azul">com regra</Selo> : <small className="nota">todas</small>}</td></tr> })}</tbody></table>
    if (R.t === 'layout') { const L = { ...R.padrao, ...(ef || {}) }; const up = (k, x) => gravar(R, o, { ...L, [k]: x })
      return <span className="linha" style={{ flexWrap: 'wrap', gap: 10 }}>
        <label className="linha">Separador <select disabled={dis} value={L.sep} onChange={(e) => up('sep', e.target.value)}><option value=";">ponto e vírgula</option><option value=",">vírgula</option><option value="\t">tabulação</option><option value="|">barra vertical</option></select></label>
        <label className="linha">Decimal <select disabled={dis} value={L.decimal} onChange={(e) => up('decimal', e.target.value)}><option value=",">vírgula</option><option value=".">ponto</option></select></label>
        <label className="linha">Data <select disabled={dis} value={L.data} onChange={(e) => up('data', e.target.value)}><option>dd/mm/aaaa</option><option>aaaa-mm-dd</option><option>ddmmaaaa</option></select></label>
        <label className="linha"><input type="checkbox" disabled={dis} checked={!!L.cabecalho} onChange={(e) => up('cabecalho', e.target.checked)} /> linha de cabeçalho</label></span> }
    return null }
  const grupos = [...new Set(REGRAS.map((r) => r.g))]
  return (<>
    <p className="nota">Regras que a empresa pode mudar a qualquer momento, sem programação. Cada uma começa no padrão, que é como o sistema sempre funcionou. A regra geral vale para todas as obras; a da obra, quando preenchida, vale sobre a geral em {obra?.codigo}. Só o diretor altera, e toda alteração fica na auditoria.</p>
    {grupos.map((g) => <section key={g} className="bloco"><div className="bloco-topo"><h3>{g}</h3></div>
      <table><thead><tr><th style={{ width: '34%' }}>Regra</th><th>Geral</th><th>Só em {obra?.codigo}</th></tr></thead>
        <tbody>{REGRAS.filter((r) => r.g === g).map((R) => { const rg = linha(R.k, null), ro = obra && linha(R.k, obra.id)
          return <tr key={R.k}><td><b>{R.titulo}</b>{R.desc && <><br /><small className="nota">{R.desc}</small></>}{(rg || ro) && <><br /><small className="nota">Alterada por {(ro || rg).por || '—'} em {dataHora((ro || rg).em)}</small></>}</td>
            <td>{R.so === 'obra' ? <small className="nota">só por obra</small> : <Editor R={R} o={null} />}</td>
            <td>{R.so === 'geral' || !obra ? <small className="nota">só geral</small> : ['tipos', 'refeicoes', 'perfis', 'layout'].includes(R.t) ? <small className="nota">usa a geral</small> : <Editor R={R} o={obra.id} />}</td></tr> })}</tbody></table></section>)}
  </>)
}
