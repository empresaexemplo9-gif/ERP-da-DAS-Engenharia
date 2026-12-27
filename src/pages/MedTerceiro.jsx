import { useState } from 'react'
import { renderToStaticMarkup } from 'react-dom/server'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Carregando, Selo, brl, num, dataBR, dataHora, mesBR, hojeISO, fimDoMes, soma, tentar, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'

// Seção 9: medição de terceiros por contrato, equipamento e período, com memória de cálculo e assinatura do terceiro por link
export const ST_MED = { rascunho: ['Rascunho', ''], aguardando_engenheiro: ['Aguardando engenheiro', 'alerta'], aguardando_diretor: ['Aguardando diretor', 'alerta'], aprovada: ['Aprovada', 'ok'], devolvida: ['Devolvida', 'ruim'], cancelada: ['Cancelada', ''] }
export const SIT_ASSIN = { sem_link: ['Sem link', ''], aguardando: ['Aguardando o terceiro', 'alerta'], aceita: ['Assinada pelo terceiro', 'ok'], contestada: ['Contestada pelo terceiro', 'ruim'], desatualizada: ['Mudou depois do envio', 'alerta'], nao_se_aplica: ['—', ''] }
export const linkAssinatura = (token) => `${location.origin}${location.pathname}#assinar/${token}`
export const periodoBR = (ini, fim) => `${dataBR(ini)} a ${dataBR(fim)}`
const TIPO_AJ = { credito: 'Crédito', adiantamento: 'Adiantamento', desconto: 'Desconto' }
const TIPO_REQ = { adiantamento: 'Adiantamento', fornecimento: 'Fornecimento', manutencao: 'Manutenção preventiva', credito: 'Crédito' }
const EFEITO = { desconta: 'desconta do valor a pagar', soma: 'soma no valor a pagar', nenhum: 'não altera a medição' }
const ORIGEM_AB = { tanque: 'tanque da obra', comboio: 'comboio', cartao: 'cartão', posto: 'posto' }
const n0 = (x) => Number(x) || 0
const h = (x) => (n0(x) ? num(x) : '—')

// Documento da medição: resumo, memória de cálculo e assinaturas. Serve à tela, à página do terceiro e à impressão.
export function DocMedicao({ d, impresso }) {
  const c = d.cab, t = d.totais, a = d.assin || {}, ind = d.indicadores
  const ret = [n0(t.iss_pct) && `ISS ${num(t.iss_pct)}%`, n0(t.inss_pct) && `INSS ${num(t.inss_pct)}%`, n0(t.caucao_pct) && `caução ${num(t.caucao_pct)}%`].filter(Boolean).join(' · ')
  const sit = (x) => (x.incluido ? 'descontado nesta medição' : x.outra ? 'descontado em outra medição' : 'não descontado')
  return (
    <div className="doc-med">
      <table className="cab"><tbody>
        <tr><th>Contratante</th><td>{c.empresa || '—'}{c.empresa_cnpj ? ` · CNPJ ${c.empresa_cnpj}` : ''}</td><th>Obra</th><td>{c.obra}</td></tr>
        <tr><th>Terceiro</th><td>{c.fornecedor}{c.cnpj ? ` · ${c.cnpj}` : ''}</td><th>Contrato</th><td>{[c.contrato && 'nº ' + c.contrato, c.objeto].filter(Boolean).join(' · ')}</td></tr>
        <tr><th>Período</th><td><b>{periodoBR(c.ini, c.fim)}</b> · competência {mesBR(c.competencia)}</td><th>Equipamento</th><td>{c.equipamento || '—'}</td></tr>
        <tr><th>Documento</th><td>{c.documento || '—'}</td><th>Código de verificação</th><td><b>{d.codigo}</b></td></tr>
      </tbody></table>

      <h4>Resumo da medição</h4>
      <div className="rolagem"><table className="resumo"><thead><tr><th>Item do contrato</th><th className="dir">Quantidade</th><th className="dir">Valor</th></tr></thead>
        <tbody>{d.itens.length === 0 && <tr><td colSpan={3} className="vazio">Nenhuma quantidade medida.</td></tr>}
          {d.itens.map((i, k) => <tr key={k}><td>{i.descricao}<br /><small className="nota">{brl(i.preco)} por {i.unidade}</small></td><td className="dir" style={{ whiteSpace: 'nowrap' }}>{num(i.quantidade, 4)} {i.unidade}</td><td className="dir">{brl(i.valor)}</td></tr>)}</tbody>
        <tfoot>
          <tr><td colSpan={2}>Valor apurado</td><td className="dir">{brl(t.bruto)}</td></tr>
          {n0(t.retencoes) > 0 && <tr><td colSpan={2}>− Retenções{ret ? ` (${ret})` : ''}</td><td className="dir">{brl(t.retencoes)}</td></tr>}
          {n0(t.creditos) > 0 && <tr><td colSpan={2}>+ Créditos</td><td className="dir">{brl(t.creditos)}</td></tr>}
          {n0(t.adiantamentos) > 0 && <tr><td colSpan={2}>− Adiantamentos</td><td className="dir">{brl(t.adiantamentos)}</td></tr>}
          {n0(t.descontos) > 0 && <tr><td colSpan={2}>− Descontos</td><td className="dir">{brl(t.descontos)}</td></tr>}
          <tr className="total"><td colSpan={2}><b>Valor a pagar</b></td><td className="dir"><b>{brl(t.liquido)}</b></td></tr>
        </tfoot></table></div>

      {d.ajustes.length > 0 && <><h4>Créditos, adiantamentos e descontos</h4>
        <div className="rolagem"><table><thead><tr><th>Tipo</th><th>Descrição</th><th>Data</th><th className="dir">Valor</th></tr></thead>
          <tbody>{d.ajustes.map((x, k) => <tr key={k}><td>{TIPO_AJ[x.tipo]}</td><td>{x.descricao}</td><td>{x.data ? dataBR(x.data) : '—'}</td><td className="dir">{x.tipo === 'credito' ? '+ ' : '− '}{brl(x.valor)}</td></tr>)}</tbody></table></div></>}

      <h4>Memória de cálculo</h4>
      {d.apontamentos.length > 0 && <><h5>Apontamentos do equipamento</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Serviço</th><th className="dir">Medidor</th><th className="dir">Trabalhadas</th><th className="dir">Parada</th><th className="dir">Disp. obra</th><th className="dir">Disp. proprietário</th><th className="dir">Diesel (L)</th></tr></thead>
          <tbody>{d.apontamentos.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td>{x.servico}</td><td className="dir">{x.medidor_ini != null || x.medidor_fim != null ? `${x.medidor_ini != null ? num(x.medidor_ini) : '—'} → ${x.medidor_fim != null ? num(x.medidor_fim) : '—'}` : '—'}</td>
            <td className="dir">{h(x.horas_trab)}</td><td className="dir">{h(x.horas_paradas)}{x.motivo_parada ? <><br /><small>{x.motivo_parada}</small></> : null}</td><td className="dir">{h(x.disp_obra)}</td><td className="dir">{h(x.disp_prop)}</td><td className="dir">{h(x.litros)}</td></tr>)}</tbody>
          {ind && <tfoot><tr><td colSpan={3}>{ind.dias} dia(s) apontado(s)</td><td className="dir">{num(ind.horas_trab)}</td><td className="dir">{num(ind.horas_paradas)}</td><td className="dir">{num(ind.disp_obra)}</td><td className="dir">{num(ind.disp_prop)}</td><td className="dir">{num(ind.litros)}</td></tr></tfoot>}</table></div>
        {ind && <p className="nota">Disponibilidade mecânica {ind.disponibilidade != null ? num(ind.disponibilidade, 1) + '%' : '—'} (horas sem parada ÷ horas totais) · utilização {ind.utilizacao != null ? num(ind.utilizacao, 1) + '%' : '—'} (horas trabalhadas ÷ horas disponíveis).</p>}</>}
      {d.viagens.length > 0 && <><h5>Viagens das fichas conferidas</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Placa</th><th className="dir">Viagens</th><th className="dir">Volume</th><th className="dir">Momento de transporte</th><th className="dir">Horas</th></tr></thead>
          <tbody>{d.viagens.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td>{x.placa}</td><td className="dir">{num(x.viagens, 0)}</td><td className="dir">{h(x.volume)}</td><td className="dir">{n0(x.momento) ? `${num(x.momento)} ${x.unidade || ''}` : '—'}</td><td className="dir">{h(x.horas)}</td></tr>)}</tbody>
          <tfoot><tr><td colSpan={2}>Total</td><td className="dir">{num(soma(d.viagens, (x) => n0(x.viagens)), 0)}</td><td className="dir">{num(soma(d.viagens, (x) => n0(x.volume)))}</td><td className="dir">{num(soma(d.viagens, (x) => n0(x.momento)))}</td><td className="dir">{num(soma(d.viagens, (x) => n0(x.horas)))}</td></tr></tfoot></table></div></>}
      {d.tickets.length > 0 && <><h5>Entradas por ticket transportadas</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Ticket</th><th>Placa</th><th>Material</th><th className="dir">Quantidade</th><th className="dir">Distância (km)</th><th className="dir">Momento</th></tr></thead>
          <tbody>{d.tickets.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td>{x.ticket || '—'}</td><td>{x.placa || '—'}</td><td>{x.insumo || '—'}</td><td className="dir">{num(x.quantidade)} {x.unidade || ''}</td><td className="dir">{h(x.distancia_km)}</td><td className="dir">{num(x.momento)}</td></tr>)}</tbody>
          <tfoot><tr><td colSpan={4}>{d.tickets.length} entrada(s)</td><td className="dir">{num(soma(d.tickets, (x) => n0(x.quantidade)))}</td><td /><td className="dir">{num(soma(d.tickets, (x) => n0(x.momento)))}</td></tr></tfoot></table></div></>}
      {d.producao.length > 0 && <><h5>Produção nos serviços do contrato</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th>Serviço</th><th className="dir">Quantidade</th><th>Un.</th><th className="dir">Volume (m³)</th></tr></thead>
          <tbody>{d.producao.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td>{x.servico}</td><td className="dir">{num(x.quantidade)}</td><td>{x.unidade}</td><td className="dir">{h(x.volume)}</td></tr>)}</tbody></table></div></>}
      {d.abastecimentos.length > 0 && <><h5>Abastecimentos fornecidos pela obra</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th className="dir">Litros</th><th>Origem</th><th className="dir">Preço do litro</th><th className="dir">Valor</th><th>Situação</th></tr></thead>
          <tbody>{d.abastecimentos.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td className="dir">{num(x.litros)}</td><td>{ORIGEM_AB[x.origem] || '—'}</td><td className="dir">{x.preco != null ? brl(x.preco) : '—'}</td><td className="dir">{x.valor != null ? brl(x.valor) : '—'}</td><td>{sit(x)}</td></tr>)}</tbody></table></div></>}
      {d.manutencoes.length > 0 && <><h5>Manutenções feitas pela obra</h5>
        <div className="rolagem"><table><thead><tr><th>Data</th><th className="dir">Horas</th><th>Descrição</th><th>Situação</th></tr></thead>
          <tbody>{d.manutencoes.map((x, k) => <tr key={k}><td>{dataBR(x.data)}</td><td className="dir">{num(x.horas)}</td><td>{x.descricao || '—'}</td><td>{sit(x)}</td></tr>)}</tbody></table></div></>}
      {d.requisicoes.length > 0 && <><h5>Requisições de compra</h5>
        <div className="rolagem"><table><thead><tr><th>Nº</th><th>Data</th><th>Tipo</th><th>Descrição</th><th className="dir">Valor</th><th>Efeito</th></tr></thead>
          <tbody>{d.requisicoes.map((x, k) => <tr key={k}><td>R-{String(x.numero).padStart(4, '0')}</td><td>{dataBR(x.data)}</td><td>{TIPO_REQ[x.tipo]}</td><td>{x.descricao}</td><td className="dir">{brl(x.valor)}</td><td>{EFEITO[x.efeito]}</td></tr>)}</tbody></table></div></>}
      {!d.apontamentos.length && !d.viagens.length && !d.tickets.length && !d.producao.length && !d.abastecimentos.length && !d.manutencoes.length && !d.requisicoes.length
        && <p className="nota">Não há apontamentos, viagens, produção, abastecimentos, manutenções nem requisições registrados para este terceiro no período. As quantidades foram informadas pela obra.</p>}

      <h4>Assinaturas</h4>
      <div className="ass">
        <div><b>Terceiro</b><br />{a.situacao === 'aceita' ? <>Assinado eletronicamente por {a.aceite_nome}{a.aceite_doc ? ` (${a.aceite_doc})` : ''}<br />em {dataHora(a.aceite_em)}{a.aceite_ip ? ` · IP ${a.aceite_ip}` : ''}</>
          : a.situacao === 'contestada' ? <>Contestada em {dataHora(a.contestado_em)}<br />{a.contestacao}</>
            : impresso ? <><br /><br />______________________________________<br />{c.fornecedor}</> : 'Ainda não assinou.'}</div>
        <div><b>{c.empresa || 'Contratante'}</b><br />
          {a.enviado_por && <>Conferida por {a.enviado_por}{a.enviado_em ? ' em ' + dataHora(a.enviado_em) : ''}<br /></>}
          {a.eng_por && <>Aprovada pelo engenheiro {a.eng_por} em {dataHora(a.eng_em)}<br /></>}
          {a.aprovado_por && <>Aprovada pelo diretor {a.aprovado_por} em {dataHora(a.aprovado_em)}</>}
          {!a.eng_por && !a.aprovado_por && (impresso ? <><br /><br />______________________________________<br />Responsável pela obra</> : !a.enviado_por && 'Aprovações da obra ainda não registradas.')}</div>
      </div>
      <p className="nota">O código de verificação {d.codigo} identifica esta versão da medição (período, quantidades, preços, retenções e acertos). Qualquer alteração muda o código e invalida a assinatura eletrônica, que precisa ser colhida de novo.</p>
    </div>
  )
}

const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (ch) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[ch]))
export function imprimirMedicao(d) {
  const w = window.open('', '_blank'); if (!w) { avisar('O navegador bloqueou a janela de impressão. Permita pop-ups para este site.', 'ruim'); return }
  const corpo = renderToStaticMarkup(<DocMedicao d={d} impresso />)
  w.document.write(`<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${esc('Medição de ' + d.cab.fornecedor + ' · ' + periodoBR(d.cab.ini, d.cab.fim))}</title><style>
    body{font:12px Arial,sans-serif;margin:24px;color:#000} h1{font-size:17px;margin:0 0 10px} h4{font-size:13px;margin:16px 0 4px;border-bottom:2px solid #000;padding-bottom:2px} h5{font-size:12px;margin:10px 0 2px}
    table{width:100%;border-collapse:collapse;margin-top:4px} th,td{border:1px solid #000;padding:4px 6px;text-align:left;vertical-align:top} th{background:#eee;font-size:11px} .dir{text-align:right} tfoot td{font-weight:bold}
    .cab th{width:14%} .cab td{width:36%} .nota{font-size:10.5px;color:#333;margin:4px 0} small{font-size:10px} .vazio{text-align:center;color:#555}
    .ass{display:grid;grid-template-columns:1fr 1fr;gap:28px;margin-top:10px} .ass div{border:1px solid #000;padding:8px;min-height:74px;font-size:11.5px} tr{page-break-inside:avoid}
  </style></head><body><h1>Medição de terceiro · resumo e memória de cálculo</h1>${corpo}<script>window.onload=()=>window.print()</script></body></html>`); w.document.close()
}

// Dados reunidos automaticamente para a medição em aberto, com os botões de desconto do diesel e da manutenção
export function Reuniao({ medicaoId, aberta, v, aoMudar }) {
  const [k, setK] = useState(0)
  const { dados: d, erro } = useDados(() => q(sb.rpc('terc_medicao_memoria', { p_id: medicaoId })), [medicaoId, v, k])
  const mudou = () => { setK((x) => x + 1); aoMudar && aoMudar() }
  const descontar = async (origem, x) => {
    const r = await perguntar(origem === 'abastecimento' ? 'Descontar o diesel fornecido' : 'Descontar a manutenção feita pela obra', [
      { k: 'valor', label: 'Valor do desconto (R$)', type: 'number', req: true, def: origem === 'abastecimento' && x.valor != null ? String(x.valor) : '',
        dica: origem === 'abastecimento' ? (x.preco != null ? `${num(x.litros)} L × ${brl(x.preco)} (preço médio das compras dos 90 dias anteriores). Altere se o contrato tiver outro preço.` : 'Não há compra de combustível nos 90 dias anteriores: informe o valor.') : 'Informe o valor combinado da manutenção (peças e mão de obra).' }],
    { msg: `${dataBR(x.data)} · ${origem === 'abastecimento' ? num(x.litros) + ' L' : (x.descricao || 'manutenção') + ' · ' + num(x.horas) + ' h'}. O desconto entra uma vez só e abate o valor a pagar desta medição.`, ok: 'Descontar' })
    if (!r) return
    const valor = Number(String(r.valor).replace(',', '.')) || 0
    if (!(valor > 0)) return avisar('Informe um valor maior que zero.', 'alerta')
    tentar(() => q(sb.rpc('terc_medicao_descontar', { p_medicao: medicaoId, p_origem: origem, p_ref: x.id, p_valor: origem === 'abastecimento' && x.valor != null && Math.abs(valor - Number(x.valor)) < 0.005 ? null : valor })), mudou, 'Desconto incluído na medição.')
  }
  const reunir = () => tentar(async () => { const n = await q(sb.rpc('terc_medicao_reunir', { p_medicao: medicaoId })); avisar(n ? `${n} acerto(s) incluído(s): requisições aprovadas e descontos previstos nas regras da obra.` : 'Nada novo para incluir.', n ? 'ok' : 'alerta') }, mudou)
  if (erro) return <Erro msg={erro} />
  if (!d) return <Carregando />
  const ind = d.indicadores, vazio = !d.apontamentos.length && !d.viagens.length && !d.tickets.length && !d.producao.length && !d.abastecimentos.length && !d.manutencoes.length && !d.requisicoes.length
  const acao = (origem, x) => (x.incluido ? <Selo tom="ok">descontado nesta medição</Selo> : x.outra ? <Selo>descontado em outra medição</Selo>
    : aberta ? <button data-grava type="button" className="link" onClick={() => descontar(origem, x)}>Descontar</button> : <small className="nota">não descontado</small>)
  return (
    <section className="bloco" style={{ marginTop: 12 }}>
      <div className="bloco-topo"><h3>Reunido no período de {periodoBR(d.cab.ini, d.cab.fim)}</h3>
        <span className="linha">{aberta && <button data-grava type="button" className="sec" onClick={reunir}>Atualizar requisições e descontos</button>}<button type="button" className="sec" onClick={() => imprimirMedicao(d)}>Imprimir resumo e memória</button></span></div>
      {d.sobrepostas.length > 0 && <p className="aviso">Há outra medição deste contrato com dias dentro deste período ({d.sobrepostas.map((s) => periodoBR(s.ini, s.fim)).join('; ')}). Confira para não pagar o mesmo dia duas vezes.</p>}
      {vazio && <p className="nota">Nada registrado para este terceiro no período: sem apontamentos do equipamento, viagens, tickets, produção, abastecimentos, manutenções ou requisições.</p>}
      {ind && d.apontamentos.length > 0 && <div className="cartoes" aria-label="Apontamentos do equipamento no período">
        <div className="kpi"><span>Horas trabalhadas</span><b>{num(ind.horas_trab)}</b><small>{ind.dias} dia(s) apontado(s)</small></div>
        <div className="kpi"><span>Parada mecânica</span><b>{num(ind.horas_paradas)}</b><small>horas</small></div>
        <div className="kpi"><span>À disposição</span><b>{num(n0(ind.disp_obra) + n0(ind.disp_prop))}</b><small>{num(ind.disp_obra)} h da obra · {num(ind.disp_prop)} h do proprietário</small></div>
        <div className="kpi"><span>Disponibilidade mecânica</span><b>{ind.disponibilidade != null ? num(ind.disponibilidade, 1) + '%' : '—'}</b><small>horas sem parada ÷ horas totais</small></div>
        <div className="kpi"><span>Utilização</span><b>{ind.utilizacao != null ? num(ind.utilizacao, 1) + '%' : '—'}</b><small>trabalhadas ÷ disponíveis</small></div></div>}
      {d.abastecimentos.length > 0 && <><h4>Abastecimentos fornecidos pela obra</h4>
        <div className="rolagem"><table><thead><tr><th>Data</th><th className="dir">Litros</th><th>Origem</th><th className="dir">Preço do litro</th><th className="dir">Valor</th><th /></tr></thead>
          <tbody>{d.abastecimentos.map((x) => <tr key={x.id}><td>{dataBR(x.data)}</td><td className="dir">{num(x.litros)}</td><td>{ORIGEM_AB[x.origem] || '—'}</td><td className="dir">{x.preco != null ? brl(x.preco) : '—'}</td><td className="dir">{x.valor != null ? brl(x.valor) : '—'}</td><td className="acoes">{acao('abastecimento', x)}</td></tr>)}</tbody></table></div></>}
      {d.manutencoes.length > 0 && <><h4>Manutenções feitas pela obra</h4>
        <div className="rolagem"><table><thead><tr><th>Data</th><th className="dir">Horas</th><th>Descrição</th><th /></tr></thead>
          <tbody>{d.manutencoes.map((x) => <tr key={x.id}><td>{dataBR(x.data)}</td><td className="dir">{num(x.horas)}</td><td>{x.descricao || '—'}</td><td className="acoes">{acao('manutencao', x)}</td></tr>)}</tbody></table></div></>}
      {!vazio && <details style={{ marginTop: 10 }}><summary>Ver a memória de cálculo completa (apontamentos, viagens, tickets, produção e requisições)</summary><DocMedicao d={d} /></details>}
    </section>
  )
}

// Assinatura eletrônica do terceiro: gera o link, acompanha a resposta e cancela
export function Assinatura({ medicaoId, aberta, escreve, antes, v, aoMudar }) {
  const [k, setK] = useState(0)
  const { dados: m } = useDados(() => q(sb.from('terc_medicoes').select('id, status, token, link_em, link_por, visto_em, aceite_nome, aceite_em, contestado_em, contestacao').eq('id', medicaoId).single()), [medicaoId, v, k])
  const { dados: lista } = useDados(() => (m ? q(sb.rpc('terc_medicao_memoria', { p_id: medicaoId })).then((d) => d.assin) : null), [m?.link_em, m?.aceite_em, m?.contestado_em, v, k])
  const mudou = () => { setK((x) => x + 1); aoMudar && aoMudar() }
  if (!m) return null
  const sit = lista?.situacao || (m.link_em ? 'aguardando' : 'sem_link'), link = m.link_em ? linkAssinatura(m.token) : null
  const gerar = () => tentar(async () => { if (antes) await antes(); await q(sb.rpc('terc_medicao_link', { p_id: medicaoId, p_acao: 'gerar' })) }, mudou, 'Link gerado. Envie ao terceiro para ele conferir e assinar.')
  const cancelar = async () => (await confirmar('O link deixa de funcionar e a assinatura ou a contestação registrada é descartada.', { titulo: 'Cancelar o link de assinatura', ok: 'Cancelar o link', perigo: true }))
    && tentar(() => q(sb.rpc('terc_medicao_link', { p_id: medicaoId, p_acao: 'cancelar' })), mudou)
  const copiar = () => navigator.clipboard?.writeText(link).then(() => avisar('Link copiado.', 'ok'), () => avisar(link, 'alerta'))
  const texto = encodeURIComponent(`Segue a medição para conferência e assinatura: ${link}`)
  return (
    <section className="bloco" style={{ marginTop: 12 }}>
      <div className="bloco-topo"><h3>Assinatura do terceiro</h3><Selo tom={SIT_ASSIN[sit][1]}>{SIT_ASSIN[sit][0]}</Selo></div>
      {sit === 'sem_link' && <p className="nota">Gere o link e envie ao terceiro: ele confere o resumo e a memória de cálculo e assina com nome e CPF ou CNPJ, sem precisar de login. A assinatura vale como o documento do terceiro para enviar a medição à aprovação.</p>}
      {sit === 'aguardando' && <p className="nota">Link gerado por {m.link_por} em {dataHora(m.link_em)}. {m.visto_em ? `O terceiro abriu em ${dataHora(m.visto_em)} e ainda não respondeu.` : 'O terceiro ainda não abriu.'}</p>}
      {sit === 'aceita' && <p className="nota">Assinada por {m.aceite_nome}{lista?.aceite_doc ? ` (${lista.aceite_doc})` : ''} em {dataHora(m.aceite_em)}{lista?.aceite_ip ? ` · IP ${lista.aceite_ip}` : ''}.</p>}
      {sit === 'contestada' && <p className="erro">Contestada em {dataHora(m.contestado_em)} · {m.contestacao}. Revise a medição e gere o link de novo.</p>}
      {sit === 'desatualizada' && <p className="aviso">A medição mudou depois que o link foi enviado{m.aceite_em ? ' e assinado' : ''}. Gere o link de novo para o terceiro conferir e assinar a versão atual.</p>}
      {link && <p className="nota" style={{ wordBreak: 'break-all' }}>{link}</p>}
      {escreve && aberta && <div className="linha">
        <button data-grava type="button" className={sit === 'sem_link' || sit === 'desatualizada' || sit === 'contestada' ? '' : 'sec'} onClick={gerar}>{sit === 'sem_link' ? 'Salvar e gerar o link para o terceiro' : 'Salvar e gerar de novo'}</button>
        {link && <><button type="button" className="sec" onClick={copiar}>Copiar link</button><a className="botao sec" href={`https://wa.me/?text=${texto}`} target="_blank" rel="noopener noreferrer">Enviar por WhatsApp</a>
          <button data-grava type="button" className="sec perigo" onClick={cancelar}>Cancelar o link</button></>}</div>}
      {escreve && !aberta && link && <div className="linha"><button type="button" className="sec" onClick={copiar}>Copiar link</button></div>}
    </section>
  )
}

// Diálogo de nova medição: por contrato ou por equipamento, com período livre
export async function novaMedicao({ obra, contratos, eqs, nomeF, contrato, ultimoFim }) {
  const hoje = hojeISO(), ini0 = ultimoFim ? new Date(new Date(ultimoFim + 'T12:00:00').getTime() + 86400000).toISOString().slice(0, 10) : hoje.slice(0, 8) + '01'
  const aprov = (contratos || []).filter((c) => c.status === 'aprovado')
  const comEq = aprov.filter((c) => c.equipamento_id)
  // o diálogo volta com o que foi digitado quando falta escolher ou o servidor recusa o período
  let v = { ini: ini0, fim: fimDoMes(ini0) }
  for (;;) {
    const campos = [
      ...(contrato ? [] : [
        { k: 'contrato', label: 'Contrato do terceiro', def: v.contrato, options: aprov.map((c) => ({ v: c.id, l: [c.numero, nomeF(c.fornecedor_id), c.objeto].filter(Boolean).join(' · ') })) },
        { k: 'equip', label: 'ou equipamento do contrato', def: v.equip, options: (eqs || []).filter((e) => comEq.some((c) => c.equipamento_id === e.id)).map((e) => ({ v: e.id, l: `${e.codigo} · ${e.descricao}` })), dica: 'Escolha um dos dois. Pelo equipamento, o sistema acha o contrato aprovado dele no período.' }]),
      { k: 'ini', label: 'Início do período', type: 'date', req: true, def: v.ini }, { k: 'fim', label: 'Fim do período', type: 'date', req: true, def: v.fim },
      { k: 'documento', label: 'Número do boletim, NF ou recibo', def: v.documento }, { k: 'vencimento', label: 'Vencimento (em branco = fim do mês + prazo do fornecedor)', type: 'date', def: v.vencimento }]
    const r = await perguntar('Nova medição do terceiro', campos, { msg: 'As quantidades já vêm reunidas dos apontamentos, das fichas de viagens, dos tickets e da produção do período. O custo entra no mês do fim do período.', ok: 'Criar medição' })
    if (!r) return null
    v = r
    if (!contrato && !r.contrato && !r.equip) { avisar('Escolha o contrato ou o equipamento.', 'alerta'); continue }
    try {
      const id = await q(sb.rpc('terc_medicao_nova', { p_obra: obra.id, p_contrato: contrato?.id || r.contrato || null, p_equipamento: contrato || r.contrato ? null : r.equip, p_ini: r.ini, p_fim: r.fim, p_documento: r.documento || null, p_vencimento: r.vencimento || null }))
      const [m] = await q(sb.from('terc_medicoes').select('*, terc_medicao_itens(item_id, quantidade), terc_medicao_ajustes(tipo, valor)').eq('id', id))
      avisar('Medição criada com as quantidades reunidas do período. Confira antes de salvar.', 'ok')
      return m
    } catch (e) { avisar(e.message, 'ruim') }
  }
}

// Lista única das medições do período: terceiros e locação, com assinatura e situação
export function MedicoesPeriodo({ contratos, eqs, nomeF, escreve, v, abrir }) {
  const { obra, eh } = useApp()
  const [ini, setIni] = useState(hojeISO().slice(0, 8) + '01'); const [fim, setFim] = useState(fimDoMes(hojeISO())); const [busca, setBusca] = useState(''); const [k, setK] = useState(0)
  const { dados, erro } = useDados(() => (ini && fim && ini <= fim ? q(sb.rpc('terc_medicoes_lista', { p_obra: obra.id, p_ini: ini, p_fim: fim })) : []), [obra.id, ini, fim, v, k])
  const nova = async () => { const m = await novaMedicao({ obra, contratos, eqs, nomeF }); if (m) { setK((x) => x + 1); abrir(m.contrato_id, m.id) } }
  const doc = (id) => tentar(async () => imprimirMedicao(await q(sb.rpc('terc_medicao_memoria', { p_id: id }))))
  // enviar, aprovar e devolver direto da lista do período (as mesmas regras da lista do contrato)
  const pode = (m, a) => (a === 'enviar' ? escreve && ['rascunho', 'devolvida'].includes(m.status) : (m.status === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) || (m.status === 'aguardando_diretor' && eh('diretor')))
  const transicao = async (m, a) => { let motivo = null
    if (a === 'devolver') { const r = await perguntar('Devolver a medição', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }]); if (!r) return; motivo = r.motivo }
    else if (a === 'enviar' && !(await confirmar('A medição segue para a aprovação do engenheiro e, depois, do diretor. Enquanto estiver em aprovação, não pode ser alterada.', { titulo: 'Enviar medição para aprovação', ok: 'Enviar' }))) return
    else if (a === 'aprovar' && !(await confirmar(m.status === 'aguardando_diretor' ? 'A aprovação lança o custo na obra e gera a conta a pagar pelo líquido.' : 'A medição segue para a aprovação do diretor.', { titulo: 'Aprovar medição', ok: 'Aprovar' }))) return
    tentar(() => q(sb.rpc('terc_medicao_transicao', { p_id: m.id, p_acao: a, p_motivo: motivo })), () => setK((x) => x + 1)) }
  const copiar = (token) => { const l = linkAssinatura(token); navigator.clipboard?.writeText(l).then(() => avisar('Link copiado.', 'ok'), () => avisar(l, 'alerta')) }
  if (erro) return <Erro msg={erro} />
  const t = busca.trim().toLowerCase()
  const linhas = (dados || []).filter((m) => !t || [m.fornecedor, m.contrato, m.equipamento, m.documento].some((x) => (x || '').toLowerCase().includes(t)))
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Medições do período</h3>
        <span className="linha"><label className="linha"><span>De</span><input type="date" value={ini} onChange={(e) => setIni(e.target.value)} aria-label="Início do período" /></label>
          <label className="linha"><span>até</span><input type="date" value={fim} onChange={(e) => setFim(e.target.value)} aria-label="Fim do período" /></label>
          <input className="busca" placeholder="Terceiro, contrato ou equipamento" value={busca} onChange={(e) => setBusca(e.target.value)} aria-label="Filtrar medições" />
          {escreve && <button data-grava onClick={nova}>+ Nova medição</button>}</span></div>
      <p className="nota">Todas as medições com dias dentro do período: contratos de terceiros (por contrato ou por equipamento) e locação de equipamentos. Aprovada pelo diretor, a medição vira conta a pagar pelo valor final, sem novo lançamento.</p>
      {!dados ? <Carregando /> : <>
        <div className="cartoes">
          <div className="kpi"><span>Medições</span><b>{linhas.length}</b><small>{linhas.filter((m) => m.status === 'aprovada').length} aprovada(s)</small></div>
          <div className="kpi"><span>Apurado</span><b>{brl(soma(linhas, (m) => n0(m.bruto)))}</b><small>quantidade × preço</small></div>
          <div className="kpi"><span>Créditos − abatimentos</span><b>{brl(soma(linhas, (m) => n0(m.creditos) - n0(m.abatimentos) - n0(m.retencoes)))}</b><small>retenções, adiantamentos e descontos</small></div>
          <div className="kpi"><span>A pagar</span><b>{brl(soma(linhas, (m) => n0(m.liquido)))}</b><small>{brl(soma(linhas.filter((m) => m.status === 'aprovada'), (m) => n0(m.liquido)))} já no contas a pagar</small></div>
          <div className="kpi"><span>Aguardando o terceiro</span><b>{linhas.filter((m) => ['aguardando', 'desatualizada', 'contestada'].includes(m.assinatura)).length}</b><small>assinatura pendente ou contestada</small></div></div>
        <div className="rolagem"><table><thead><tr><th>Período</th><th>Terceiro e contrato</th><th>Equipamento</th><th className="dir">Apurado</th><th className="dir">Retenções</th><th className="dir">Créditos</th><th className="dir" title="Adiantamentos e descontos">Abatimentos</th><th className="dir">A pagar</th><th>Situação e assinatura</th><th /></tr></thead>
          <tbody>{linhas.length === 0 && <tr><td colSpan={10} className="vazio">Nenhuma medição com dias neste período.</td></tr>}
            {linhas.map((m) => <tr key={m.id}>
              <td style={{ whiteSpace: 'nowrap' }}>{periodoBR(m.ini, m.fim)}<br /><small className="nota">competência {mesBR(m.competencia)}{m.sobreposta ? ' · período sobreposto a outra medição' : ''}</small></td>
              <td>{m.fornecedor || '—'}<br /><small className="nota">{m.contrato}{m.documento ? ' · ' + m.documento : ''}</small></td>
              <td>{m.equipamento || '—'}{m.horas != null && <><br /><small className="nota">{num(m.horas)} h trabalhadas{n0(m.horas_paradas) ? ` · ${num(m.horas_paradas)} h paradas` : ''}</small></>}</td>
              <td className="dir">{brl(m.bruto)}</td><td className="dir">{n0(m.retencoes) ? brl(m.retencoes) : '—'}</td><td className="dir">{n0(m.creditos) ? brl(m.creditos) : '—'}</td><td className="dir">{n0(m.abatimentos) ? brl(m.abatimentos) : '—'}</td>
              <td className="dir"><b className={n0(m.liquido) < 0 ? 'neg' : ''}>{brl(m.liquido)}</b></td>
              <td><Selo tom={ST_MED[m.status][1]}>{ST_MED[m.status][0]}</Selo>{' '}{m.tipo === 'locacao' ? <small className="nota">fatura do locador</small> : <><Selo tom={SIT_ASSIN[m.assinatura][1]}>{SIT_ASSIN[m.assinatura][0]}</Selo>{m.aceite_nome && m.assinatura === 'aceita' && <><br /><small className="nota">{m.aceite_nome} · {dataHora(m.aceite_em)}</small></>}</>}{m.anexos > 0 && <><br /><small className="nota">{m.anexos} anexo(s)</small></>}</td>
              <td className="acoes" style={{ whiteSpace: 'normal' }}>{m.tipo === 'terceiro'
                ? <><button className="link" onClick={() => abrir(m.contrato_id, ['rascunho', 'devolvida'].includes(m.status) && escreve ? m.id : null)}>Abrir</button><button className="link" onClick={() => doc(m.id)}>Documento</button>{m.token && <button className="link" onClick={() => copiar(m.token)}>Copiar link</button>}
                  {pode(m, 'enviar') && <button data-grava className="link" onClick={() => transicao(m, 'enviar')}>Enviar para aprovação</button>}
                  {pode(m, 'aprovar') && <><button data-grava className="link" onClick={() => transicao(m, 'aprovar')}>Aprovar</button><button data-grava className="link" onClick={() => transicao(m, 'devolver')}>Devolver</button></>}</>
                : <small className="nota">em Equipamentos, medição de locação</small>}</td></tr>)}</tbody>
          {linhas.length > 0 && <tfoot><tr><td colSpan={3}>Total</td><td className="dir">{brl(soma(linhas, (m) => n0(m.bruto)))}</td><td className="dir">{brl(soma(linhas, (m) => n0(m.retencoes)))}</td><td className="dir">{brl(soma(linhas, (m) => n0(m.creditos)))}</td>
            <td className="dir">{brl(soma(linhas, (m) => n0(m.abatimentos)))}</td><td className="dir">{brl(soma(linhas, (m) => n0(m.liquido)))}</td><td colSpan={2} /></tr></tfoot>}</table></div></>}
    </section>
  )
}
